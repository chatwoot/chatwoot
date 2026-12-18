require 'rails_helper'

RSpec.describe Llm::BedrockProvider do
  let(:model) { 'us.amazon.ergo-1.0' }
  let(:url) { 'https://bedrock-runtime.us-east-1.amazonaws.com/openai/v1/chat/completions' }
  let(:response) do
    { model: model, choices: [{ message: { role: 'assistant', content: 'Hello' } }], usage: { prompt_tokens: 1, completion_tokens: 1 } }
  end

  before do
    create(:installation_config, name: 'CAPTAIN_BEDROCK_API_KEY', value: 'bedrock-key')
    create(:installation_config, name: 'CAPTAIN_BEDROCK_REGION', value: 'us-east-1')
    Llm::Config.reset!
    Llm::Config.initialize!
    stub_request(:post, url).to_return(status: 200, body: response.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  after do
    InstallationConfig.where(name: %w[CAPTAIN_BEDROCK_API_KEY CAPTAIN_BEDROCK_REGION]).destroy_all
    Llm::Config.reset!
    Llm::Config.initialize!
  end

  it 'sends Ergo requests to Bedrock with the Bedrock key and system role' do
    Llm::Config.with_api_key('openai-key', api_base: 'https://api.openai.com/v1') do |context|
      context.chat(model: model).with_instructions('Be brief').ask('Hi')
    end

    expect(WebMock).to(have_requested(:post, url).with do |request|
      body = JSON.parse(request.body)
      request.headers['Authorization'] == 'Bearer bedrock-key' && body['model'] == model &&
        body['messages'].pluck('role') == %w[system user] && body['max_completion_tokens'] == 8192 &&
        !body.key?('temperature') && !body.key?('reasoning_effort')
    end)
  end

  it 'prices replies that read from or write to the Bedrock prompt cache' do
    usage = { prompt_tokens: 12_552, completion_tokens: 82, prompt_tokens_details: { cached_tokens: 12_448, cache_write_tokens: 100 } }
    stub_request(:post, url).to_return(status: 200, body: response.merge(usage: usage).to_json, headers: { 'Content-Type' => 'application/json' })

    message = Llm::Config.with_api_key('openai-key', api_base: 'https://api.openai.com/v1') { |context| context.chat(model: model).ask('Hi') }

    # 4 input, 82 output, 12,448 cache read and 100 cache write tokens at the US prices on the Ergo model card
    expect(message.cost.total).to be_within(0.000001).of(0.000823)
  end

  it 'keeps other models on OpenAI' do
    expect(RubyLLM.chat(model: 'gpt-6-luna').provider.slug).to eq('openai')
  end

  it 'uses Chat Completions and the lowest reasoning effort Ergo accepts when a feature runs without reasoning' do
    expect(Captain::ResponsesConfig.options(model: model, temperature: 0.5, feature: 'copilot_workflows'))
      .to eq(temperature: nil, thinking: { effort: :low })
  end

  it 'keeps a feature reasoning effort that Ergo supports' do
    expect(Llm::FeatureRouter.reasoning_effort(feature: 'document_faq_generation', model: model)).to eq(:medium)
  end

  it 'sends the reasoning effort to Bedrock' do
    Llm::Config.with_api_key('openai-key', api_base: 'https://api.openai.com/v1') do |context|
      context.chat(model: model).with_thinking(effort: :low).ask('Hi')
    end

    expect(WebMock).to(have_requested(:post, url).with { |request| JSON.parse(request.body)['reasoning_effort'] == 'low' })
  end
end
