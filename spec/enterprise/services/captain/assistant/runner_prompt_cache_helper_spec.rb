require 'rails_helper'

RSpec.describe Captain::Assistant::RunnerPromptCacheHelper do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, guardrails: ['Never share internal pricing.']) }
  let(:conversation) { create(:conversation, account: account) }
  let(:breakpoint) { { 'mode' => 'explicit' } }
  let(:reply) { { reasoning: 'Greeting', handoff: false, response_parts: [{ text: 'Hi', citation_indexes: [] }] }.to_json }
  let(:outputs) { [] }
  let(:requests) { [] }

  before do
    allow(RubyLLM.config).to receive(:openai_api_key).and_return('test-key')
    stub_request(:post, 'https://api.openai.com/v1/responses').to_return do |request|
      requests << JSON.parse(request.body)
      output = outputs.shift || { type: 'message', role: 'assistant', content: [{ type: 'output_text', text: reply }] }
      body = { model: requests.last['model'], status: 'completed', output: [output], usage: { input_tokens: 1, output_tokens: 1 } }
      { status: 200, headers: { 'Content-Type' => 'application/json' }, body: body.to_json }
    end
  end

  def generate_response(model:, conversation: self.conversation)
    account.update!(captain_models: { 'assistant' => model })
    Captain::Assistant::AgentRunnerService.new(assistant: assistant, conversation: conversation)
                                          .generate_response(message_history: [{ role: 'user', content: 'Hello' }])
  end

  def system_messages(request)
    request['input'].select { |item| item['role'] == 'system' }
  end

  it 'sends GPT-6 models the same marked instructions in every conversation' do
    generate_response(model: 'gpt-6-luna')
    travel_to(2.hours.from_now) { generate_response(model: 'gpt-6-luna', conversation: create(:conversation, account: account)) }
    first, second = requests.map { |request| system_messages(request) }

    expect(first.first['content'].sole).to include('text' => include('Never share internal pricing.'), 'prompt_cache_breakpoint' => breakpoint)
    expect(second.first).to eq(first.first)
    expect(second.last).not_to eq(first.last)
    expect(second.last.to_json).to include('# Current Time')
    expect(second.last.to_json).not_to include('prompt_cache_breakpoint')
  end

  it 'sends the same text, unmarked, to models that reject breakpoints' do
    freeze_time
    generate_response(model: 'gpt-6-luna')
    generate_response(model: 'gpt-5.2')
    marked, unmarked = requests
    static, per_request = system_messages(marked)

    expect(static['content'].sole['text'] + per_request['content']).to eq(unmarked['instructions'])
    expect(unmarked.to_json).not_to include('prompt_cache_breakpoint')
  end

  it 'marks the instructions of the scenario that takes over after a handoff' do
    scenario = create(:captain_scenario, assistant: assistant, account: account, instruction: 'Ask for the order number first.')
    outputs << { type: 'function_call', call_id: 'call_1', name: "handoff_to_#{scenario.handoff_key}", arguments: '{}' }

    generate_response(model: 'gpt-6-luna')
    static, *per_request = system_messages(requests.second)

    expect(static['content'].sole).to include('text' => include('Ask for the order number first.'), 'prompt_cache_breakpoint' => breakpoint)
    expect(per_request.size).to eq(1)
  end

  it 'leaves the instructions whole for a custom endpoint, which uses Chat Completions' do
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://llm.example.com')
    request = stub_request(:post, 'https://api.openai.com/v1/chat/completions')
              .with { |sent| JSON.parse(sent.body)['messages'].pluck('role') == %w[developer user] && sent.body.exclude?('prompt_cache_breakpoint') }
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                         body: { choices: [{ message: { role: 'assistant', content: reply }, finish_reason: 'stop' }] }.to_json)

    generate_response(model: 'gpt-6-luna')

    expect(request).to have_been_requested.once
  end
end
