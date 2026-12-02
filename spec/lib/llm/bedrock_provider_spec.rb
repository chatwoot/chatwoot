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

  it 'keeps other models on OpenAI' do
    expect(RubyLLM.chat(model: 'gpt-6-luna').provider.slug).to eq('openai')
  end

  it 'does not enable OpenAI-only options for Ergo' do
    expect(Captain::ResponsesConfig.options(model: model, temperature: 0.5, feature: 'assistant')).to eq(temperature: nil)
  end
end
