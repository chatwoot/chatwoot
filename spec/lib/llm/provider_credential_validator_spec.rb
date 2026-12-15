# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Llm::ProviderCredentialValidator do
  let(:mock_chat) { instance_double(RubyLLM::Chat) }
  let(:mock_config) { RubyLLM::Configuration.new }
  let(:mock_context) { instance_double(RubyLLM::Context, config: mock_config) }

  before do
    allow(Llm::Config).to receive(:context_for) do |settings, **_opts|
      mock_config.openai_api_key = settings['openai_api_key']
      mock_config.openai_api_base = settings['openai_endpoint'] && "#{settings['openai_endpoint'].chomp('/')}/v1"
      mock_config.anthropic_api_key = settings['anthropic_api_key']
      mock_config.bedrock_api_key = settings['bedrock_api_key']
      mock_config.bedrock_secret_key = settings['bedrock_secret_key']
      mock_config.bedrock_region = settings['bedrock_region']
      mock_config.openrouter_api_key = settings['openrouter_api_key']
      mock_config.gemini_api_key = settings['gemini_api_key']
      mock_context
    end
    allow(mock_context).to receive(:chat).and_return(mock_chat)
    allow(mock_chat).to receive(:with_max_output_tokens).and_return(mock_chat)
    allow(mock_chat).to receive(:with_thinking).and_return(mock_chat)
    allow(mock_chat).to receive(:ask).and_return(instance_double(RubyLLM::Message, content: 'Hi'))
  end

  after { GlobalConfig.clear_cache }

  def ruby_llm_error(klass, message, status: nil)
    response = status ? instance_double(Faraday::Response, status: status, body: message) : nil
    klass.new(message, response: response)
  end

  it 'does not probe providers whose credentials did not change or were cleared' do
    result = described_class.validate_changes(
      submitted_settings: { 'anthropic_api_key' => 'same-key', 'openai_api_key' => '' },
      saved_settings: { 'anthropic_api_key' => 'same-key', 'openai_api_key' => 'old-key' }
    )

    expect(result).to be_valid
    expect(result.warnings).to be_empty
    expect(mock_context).not_to have_received(:chat)
  end

  it 'does not probe a provider with incomplete credentials such as Bedrock without a region' do
    result = described_class.validate_changes(
      submitted_settings: { 'bedrock_api_key' => 'ak', 'bedrock_secret_key' => 'sk' },
      saved_settings: {}
    )

    expect(result).to be_valid
    expect(mock_context).not_to have_received(:chat)
  end

  it 'probes a newly configured provider with max_output_tokens 1 and passes on HTTP 200' do
    result = described_class.validate_changes(
      submitted_settings: { 'anthropic_api_key' => 'new-anthropic-key' },
      saved_settings: {}
    )

    expect(result).to be_valid
    expect(result.warnings).to be_empty
    expect(mock_context).to have_received(:chat).with(model: 'claude-haiku-5-5', provider: 'anthropic')
    expect(mock_chat).to have_received(:with_max_output_tokens).with(1)
    expect(mock_chat).not_to have_received(:with_thinking)
    expect(mock_chat).to have_received(:ask).with('Hi')
  end

  it 'disables reasoning when probing a standard OpenAI model that requires reasoning effort none' do
    result = described_class.validate_changes(
      submitted_settings: { 'openai_api_key' => 'new-openai-key' },
      saved_settings: {}
    )

    expect(result).to be_valid
    expect(mock_context).to have_received(:chat).with(model: 'gpt-6-luna', provider: 'openai')
    expect(mock_chat).to have_received(:with_max_output_tokens).with(1)
    expect(mock_chat).to have_received(:with_thinking).with(effort: :none)
  end

  it 'prefers an explicitly selected feature model for the provider over the fallback probe model' do
    result = described_class.validate_changes(
      submitted_settings: { 'bedrock_api_key' => 'ak', 'bedrock_secret_key' => 'sk', 'bedrock_region' => 'eu-central-1' },
      saved_settings: {},
      feature_models: { 'assistant' => 'bedrock:eu.anthropic.claude-haiku-5-5' }
    )

    expect(result).to be_valid
    expect(mock_context).to have_received(:chat).with(model: 'eu.anthropic.claude-haiku-5-5', provider: 'bedrock')
  end

  it 'rejects invalid credentials on UnauthorizedError (401)' do
    allow(mock_chat).to receive(:ask).and_raise(ruby_llm_error(RubyLLM::UnauthorizedError, 'invalid x-api-key', status: 401))

    result = described_class.validate_changes(
      submitted_settings: { 'anthropic_api_key' => 'bad-key' },
      saved_settings: {}
    )

    expect(result).not_to be_valid
    expect(result.errors).to eq(['Anthropic rejected these credentials. Check the credentials and try again.'])
  end

  it 'rejects accounts with insufficient credits on PaymentRequiredError, Anthropic 400, and OpenAI quota 429' do
    allow(mock_chat).to receive(:ask).and_raise(ruby_llm_error(RubyLLM::PaymentRequiredError, 'Insufficient credits', status: 402))
    openrouter_result = described_class.validate_changes(submitted_settings: { 'openrouter_api_key' => 'or-key' }, saved_settings: {})

    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::BadRequestError, 'Your credit balance is too low to access the Anthropic API', status: 400)
    )
    anthropic_result = described_class.validate_changes(submitted_settings: { 'anthropic_api_key' => 'ant-key' }, saved_settings: {})

    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::RateLimitError, 'You exceeded your current quota, please check your plan and billing details', status: 429)
    )
    openai_result = described_class.validate_changes(submitted_settings: { 'openai_api_key' => 'oa-key' }, saved_settings: {})

    expect(openrouter_result.errors.first).to include('OpenRouter', 'no available credits')
    expect(anthropic_result.errors.first).to include('Anthropic', 'no available credits')
    expect(openai_result.errors.first).to include('OpenAI', 'no available credits')
  end

  it 'rejects Gemini invalid API key BadRequestError' do
    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::BadRequestError, 'API key not valid. Please pass a valid API key.', status: 400)
    )

    result = described_class.validate_changes(submitted_settings: { 'gemini_api_key' => 'bad-gemini' }, saved_settings: {})

    expect(result).not_to be_valid
    expect(result.errors).to eq(['Google Gemini rejected these credentials. Check the credentials and try again.'])
  end

  it 'warns without blocking on Bedrock fallback AccessDeniedException and custom OpenAI endpoint fallback errors' do
    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::ForbiddenError, 'AccessDeniedException: User is not authorized to perform bedrock:InvokeModel', status: 403)
    )
    bedrock_result = described_class.validate_changes(
      submitted_settings: { 'bedrock_api_key' => 'ak', 'bedrock_secret_key' => 'sk', 'bedrock_region' => 'us-east-1' },
      saved_settings: {}
    )

    allow(mock_chat).to receive(:ask).and_raise(ruby_llm_error(RubyLLM::Error, 'model not found', status: 404))
    custom_openai_result = described_class.validate_changes(
      submitted_settings: { 'openai_api_key' => 'custom-key', 'openai_endpoint' => 'https://proxy.example.test' },
      saved_settings: {}
    )

    expect(bedrock_result).to be_valid
    expect(bedrock_result.warnings.first).to include('Amazon Bedrock', 'default test model could not be verified')
    expect(custom_openai_result).to be_valid
    expect(custom_openai_result.warnings.first).to include('OpenAI', 'default test model could not be verified')
  end

  it 'rejects HTTP 404 when probing an explicitly selected model' do
    allow(mock_chat).to receive(:ask).and_raise(ruby_llm_error(RubyLLM::Error, 'model not found', status: 404))

    result = described_class.validate_changes(
      submitted_settings: { 'bedrock_api_key' => 'ak', 'bedrock_secret_key' => 'sk', 'bedrock_region' => 'us-east-1' },
      saved_settings: {},
      feature_models: { 'assistant' => 'bedrock:eu.anthropic.claude-haiku-5-5' }
    )

    expect(result).not_to be_valid
    expect(result.errors.first).to include('Amazon Bedrock', 'rejected the test request')
  end

  it 'warns without blocking on transient upstream errors and network timeouts' do
    allow(mock_chat).to receive(:ask).and_raise(Faraday::TimeoutError.new('execution expired'))
    timeout_result = described_class.validate_changes(submitted_settings: { 'anthropic_api_key' => 'ant-key' }, saved_settings: {})

    allow(mock_chat).to receive(:ask).and_raise(ruby_llm_error(RubyLLM::ServiceUnavailableError, 'overloaded', status: 503))
    outage_result = described_class.validate_changes(submitted_settings: { 'anthropic_api_key' => 'ant-key' }, saved_settings: {})

    expect(timeout_result).to be_valid
    expect(timeout_result.warnings).to eq(['Anthropic could not be reached to verify credentials.'])
    expect(outage_result).to be_valid
    expect(outage_result.warnings).to eq(['Anthropic could not be verified because the provider is temporarily unavailable.'])
  end

  it 'redacts submitted API keys from logged failure messages' do
    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::UnauthorizedError, 'Incorrect API key provided: sk-secret-12345', status: 401)
    )
    allow(Rails.logger).to receive(:warn)

    described_class.validate_changes(submitted_settings: { 'openai_api_key' => 'sk-secret-12345' }, saved_settings: {})

    expect(Rails.logger).to have_received(:warn).with(include('[FILTERED]'))
    expect(Rails.logger).not_to have_received(:warn).with(include('sk-secret-12345'))
  end

  it 'ignores cleared saved feature models when probing changed credentials' do
    create(:installation_config, name: 'CAPTAIN_FEATURE_MODELS', value: { 'assistant' => 'bedrock:eu.anthropic.claude-haiku-5-5' })
    GlobalConfig.clear_cache

    result = described_class.validate_changes(
      submitted_settings: { 'bedrock_api_key' => 'ak', 'bedrock_secret_key' => 'sk', 'bedrock_region' => 'us-east-1' },
      saved_settings: {},
      feature_models: {}
    )

    expect(result).to be_valid
    expect(mock_context).to have_received(:chat).with(model: 'global.anthropic.claude-haiku-5-5', provider: 'bedrock')
  end

  it 'warns without blocking on per-minute rate limits and Bedrock fallback ValidationException (400)' do
    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::RateLimitError, 'Quota exceeded for metric requests per minute', status: 429)
    )
    rate_limit_result = described_class.validate_changes(submitted_settings: { 'gemini_api_key' => 'gem-key' }, saved_settings: {})

    allow(mock_chat).to receive(:ask).and_raise(
      ruby_llm_error(RubyLLM::BadRequestError, 'ValidationException: Inference profile is not supported in this region', status: 400)
    )
    bedrock_result = described_class.validate_changes(
      submitted_settings: { 'bedrock_api_key' => 'ak', 'bedrock_secret_key' => 'sk', 'bedrock_region' => 'ap-south-1' },
      saved_settings: {}
    )

    expect(rate_limit_result).to be_valid
    expect(rate_limit_result.warnings).to eq(['Google Gemini rate-limited the verification request.'])
    expect(bedrock_result).to be_valid
    expect(bedrock_result.warnings.first).to include('Amazon Bedrock', 'default test model could not be verified')
  end

  it 'warns without probing remaining providers once the total validation timeout budget is exhausted' do
    start = Time.current
    allow(Time).to receive(:current).and_return(start, start + 1, start + 13)

    result = described_class.validate_changes(
      submitted_settings: { 'openai_api_key' => 'oa-key', 'anthropic_api_key' => 'ant-key' },
      saved_settings: {}
    )

    expect(result).to be_valid
    expect(mock_context).to have_received(:chat).once
    expect(result.warnings).to eq(['Anthropic could not be reached to verify credentials.'])
  end
end
