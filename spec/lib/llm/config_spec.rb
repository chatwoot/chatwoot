require 'rails_helper'

RSpec.describe Llm::Config do
  # The settings are cached in Redis, which the example's database rollback does not clear.
  after { GlobalConfig.clear_cache }

  def save_config(name, value)
    InstallationConfig.find_or_initialize_by(name: name).update!(value: value)
  end

  it 'gives RubyLLM the saved settings of the providers config/llm.yml lists, and no other setting' do
    request_timeout = RubyLLM.config.request_timeout
    save_config('CAPTAIN_OPEN_AI_ENDPOINT', 'https://example.test/')
    save_config('CAPTAIN_OPENROUTER_API_KEY', 'openrouter-key')
    save_config('CAPTAIN_LLM_PROVIDER_SETTINGS', { 'anthropic_api_key' => 'anthropic-key', 'gemini_api_key' => '', 'request_timeout' => 1 })

    described_class.initialize!

    expect(RubyLLM.config).to have_attributes(openai_api_base: 'https://example.test/v1', openrouter_api_key: 'openrouter-key',
                                              anthropic_api_key: 'anthropic-key', request_timeout: request_timeout)
    expect(described_class.saved_providers).to include('anthropic', 'openrouter')
    expect(described_class.saved_providers).not_to include('gemini', 'xai')
  end

  it 'applies credentials saved after the first request, and drops cleared ones, without a restart' do
    described_class.initialize!
    expect(described_class.provider_ready?('anthropic')).to be false

    save_config('CAPTAIN_LLM_PROVIDER_SETTINGS', { 'anthropic_api_key' => 'anthropic-key' })
    expect(described_class.provider_ready?('anthropic')).to be true

    save_config('CAPTAIN_LLM_PROVIDER_SETTINGS', nil)
    save_config('CAPTAIN_OPEN_AI_ENDPOINT', nil)
    expect(described_class.provider_ready?('anthropic')).to be false
    expect(RubyLLM.config.openai_api_base).to be_nil
  end
end
