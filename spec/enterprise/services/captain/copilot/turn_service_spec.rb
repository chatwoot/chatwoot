require 'rails_helper'

RSpec.describe Captain::Copilot::TurnService do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:thread) { create(:captain_copilot_thread, account: account, user: user) }
  let(:message) { create(:captain_copilot_message, account: account, copilot_thread: thread) }
  let(:run) { CopilotRun::Turn.create!(account: account, user: user, copilot_thread: thread, copilot_message: message) }
  let(:service) { described_class.new(run, run.claim) }
  let(:steps) { thread.copilot_messages.assistant_thinking.order(:id).map { |step| step.message.slice('content', 'status') } }

  before do
    InstallationConfig.find_or_create_by(name: 'CAPTAIN_OPEN_AI_API_KEY') { |config| config.value = 'test-key' }
  end

  it 'answers with its own prompt, which names the business and leaves out the old prompt' do
    thread.assistant.update!(config: thread.assistant.config.merge('product_name' => 'Acme Travel', 'feature_citation' => true))
    prompt = service.instance_variable_get(:@messages).first[:content]

    expect(prompt).to start_with('You are Copilot').and include('support the customers of Acme Travel')
    expect(prompt).not_to include('[Identity]')
  end

  it 'sends account problems to Chatwoot support only on Cloud, and to the installation administrator when self-hosted' do
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
    cloud = described_class.new(run, run.claim).instance_variable_get(:@messages).first[:content]
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false)
    self_hosted = described_class.new(run, run.claim).instance_variable_get(:@messages).first[:content]

    expect(cloud).to include("suggest Chatwoot support or the account's administrator, who can.")
    expect(self_hosted).to include('suggest the administrator of this Chatwoot installation, who can.')
    expect(self_hosted).not_to include('Chatwoot support')
  end

  it 'offers the Chatwoot docs search only when its URL is set, and tells Copilot to use it' do
    allow(GlobalConfig).to receive(:get_value).and_call_original
    allow(GlobalConfig).to receive(:get_value).with('CAPTAIN_CHATWOOT_DOCS_URL').and_return('https://docs.example.com/hc/user-guide')
    with_docs = described_class.new(run, run.claim)
    allow(GlobalConfig).to receive(:get_value).with('CAPTAIN_CHATWOOT_DOCS_URL').and_return('')
    without_docs = described_class.new(run, run.claim)

    expect(with_docs.instance_variable_get(:@tools).map(&:name)).to include('search_chatwoot_docs')
    expect(with_docs.instance_variable_get(:@messages).first[:content]).to include('call search_chatwoot_docs first')
    expect(without_docs.instance_variable_get(:@tools).map(&:name)).not_to include('search_chatwoot_docs')
    expect(without_docs.instance_variable_get(:@messages).first[:content]).to include("you cannot check Chatwoot's documentation")
    expect(without_docs.instance_variable_get(:@messages).first[:content]).not_to include('search_chatwoot_docs')
  end

  # RubyLLM calls these around every tool call.
  it 'writes one plain line per step, marks a failed step, and adds a warning line for a failed tool without a step line' do
    service.send(:start_tool_call, RubyLLM::ToolCall.new(id: 'call-1', name: 'search_contacts', arguments: {}))
    service.send(:finish_tool_call, { contacts: [] })
    service.send(:start_tool_call, RubyLLM::ToolCall.new(id: 'call-2', name: 'get_contact', arguments: { contact_id: 1 }))
    service.send(:finish_tool_call, { error: 'Contact not found' })
    service.send(:start_tool_call, RubyLLM::ToolCall.new(id: 'call-3', name: 'act', arguments: {}))
    service.send(:finish_tool_call, { error: 'There are no records to change' })

    expect(steps).to eq([{ 'content' => 'Searching contacts' }, { 'content' => 'Looking up a contact', 'status' => 'failed' },
                         { 'content' => "Couldn't finish this step", 'status' => 'failed' }])
  end

  it 'logs the numbers no tool result supports without asking the model again' do
    run.tool_calls.create!(call_id: 'call-1', name: 'get_data', status: :completed, result: { groups: [{ value: 10 }, { value: 20 }] })
    draft = RubyLLM::Message.new(role: :assistant, content: { content: 'Email takes 10 hours, chat 20, and 15 on average.' }.to_json)
    llm = instance_double(RubyLLM::Chat, messages: [draft], complete?: true)
    allow(Rails.logger).to receive(:info)

    expect(service.send(:complete_with_number_check, llm)).to eq(:complete)
    expect(Rails.logger).to have_received(:info).with("[Copilot] run #{run.id} number check found 1 unsupported numbers: 15")
  end

  it 'keeps the links a tool returned and removes the links it made up' do
    guide = 'https://help.example.com/hc/docs/articles/refunds?lang=en&ref=copilot'
    run.tool_calls.create!(call_id: 'call-1', name: 'get_data', status: :completed,
                           result: { rows: [{ url: '/app/accounts/1/conversations/5' }], article: guide })
    answer = "See [#5](/app/accounts/1/conversations/5), [the guide](#{guide}) and [pricing](https://example.com/pricing)."
    llm = instance_double(RubyLLM::Chat, messages: [RubyLLM::Message.new(role: :assistant, content: { content: answer }.to_json)])

    service.send(:finish, llm)

    expect(thread.copilot_messages.assistant.last.message['content'])
      .to eq("See [#5](/app/accounts/1/conversations/5), [the guide](#{guide}) and pricing.")
  end

  describe 'the final answer' do
    let(:blank) { RubyLLM::Message.new(role: :assistant, content: { name: 'get_report', arguments: { by: 'range' } }.to_json) }
    let(:llm) { instance_double(RubyLLM::Chat, messages: [blank], complete?: true) }

    before do
      allow(llm).to receive(:with_tool_options).with(choice: :none).and_return(llm)
      allow(llm).to receive(:with_provider_options).with({}).and_return(llm)
      allow(llm).to receive(:with_schema).with(Captain::Copilot::AnswerSchema).and_return(llm)
      allow(llm).to receive(:add_message) { |message| llm.messages << RubyLLM::Message.new(message) }
    end

    it 'asks once more without tools when the model ends the turn without an answer' do
      answer = { reasoning: 'From the report', content: 'You had 42 conversations.', reply_suggestion: false }.to_json
      allow(llm).to receive(:step) { llm.messages << RubyLLM::Message.new(role: :assistant, content: answer) }

      expect(service.send(:complete_loop, llm)).to eq(:complete)
      expect(llm).to have_received(:with_tool_options).with(choice: :none)
      expect(llm.messages.last.content).to eq(answer)
    end

    it 'fails the turn instead of completing it when the answer is still blank' do
      allow(llm).to receive(:step) { llm.messages << RubyLLM::Message.new(role: :assistant, content: '{}') }

      expect { service.send(:complete_loop, llm) }.to raise_error(Captain::Copilot::EmptyAnswerError)
      expect(llm).to have_received(:step).once
    end
  end

  it 'sends a forced JSON format only to models that still call tools with it' do
    create(:installation_config, name: 'CAPTAIN_BEDROCK_API_KEY', value: 'bedrock-key')
    create(:installation_config, name: 'CAPTAIN_BEDROCK_REGION', value: 'us-east-1')
    Llm::Config.reset!
    gpt_options = service.send(:build_chat).provider_options
    account.update!(captain_models: { 'copilot_workflows' => 'us.amazon.ergo-1.0' })

    expect(gpt_options).to be_present
    expect(described_class.new(run, run.claim).send(:build_chat).provider_options).to be_blank
  ensure
    Llm::Config.reset!
  end

  it 'writes no line for a review, which shows its own card, or while the turn waits for it' do
    service.send(:start_tool_call, RubyLLM::ToolCall.new(id: 'call-1', name: 'review_conversations', arguments: {}))
    service.send(:wait_for_background_run)

    expect(steps).to be_empty
    expect(run.reload).to be_awaiting_background_run
  end
end
