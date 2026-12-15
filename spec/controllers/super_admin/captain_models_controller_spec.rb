require 'rails_helper'

RSpec.describe 'Super Admin Captain models', type: :request do
  let(:super_admin) { create(:super_admin) }

  # The feature defaults are cached in Redis, which the example's database rollback does not clear.
  after { GlobalConfig.clear_cache }

  it 'requires a signed-in super admin' do
    patch '/super_admin/captain_models', params: { feature_models: { editor: 'gpt-5.1' } }

    expect(response).to have_http_status(:redirect)
    expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS')&.value).to be_nil
  end

  context 'when signed in' do
    before do
      sign_in(super_admin, scope: :super_admin)
      allow(Llm::ProviderCredentialValidator).to receive(:validate_changes)
        .and_return(Llm::ProviderCredentialValidator::Result.new(errors: [], warnings: []))
    end

    it 'shows a model field for every feature that can change provider, and none for the OpenAI-only ones' do
      get '/super_admin/app_config?config=captain'
      document = Nokogiri::HTML(response.body)

      expect(response).to have_http_status(:success)
      Llm::Models.configurable_features_by_surface.values.flatten.each do |feature_key|
        expect(document.at_css("input[name='feature_models[#{feature_key}]'][data-model-input]")).to be_present
      end
      expect(document.at_css("input[name='feature_models[audio_transcription]']")).to be_nil
      expect(document.at_css("input[name='feature_models[editor]']")['placeholder']).to eq('Use default: GPT-6 Luna (gpt-6-luna)')
      expect(response.body).to include('Shared across surfaces', 'Internal', 'Always on OpenAI')
      expect(document.css('#captain-providers input').pluck('name')).to include(
        'provider_settings[openai_api_key]', 'provider_settings[openai_endpoint]', 'provider_settings[openrouter_api_key]'
      )
      expect(document.at_css("input[name='app_config[CAPTAIN_OPEN_AI_API_KEY]']")).to be_nil
    end

    it 'suggests registry models only from providers with saved credentials' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_LLM_PROVIDER_SETTINGS').update!(value: { 'anthropic_api_key' => 'anthropic-key' })

      get '/super_admin/app_config?config=captain'
      suggestions = Nokogiri::HTML(response.body).css('#captain-model-options [data-model-option]').pluck('data-model-option')

      expect(suggestions).to include('gpt-5.2', 'anthropic:claude-haiku-5-5')
      expect(suggestions.grep(/\Axai:/)).to be_empty
    end

    it 'saves feature defaults and provider settings, and the router uses the defaults' do
      patch '/super_admin/captain_models', params: {
        feature_models: { editor: ' anthropic:claude-haiku-5-5 ', assistant: '', unknown_feature: 'gpt-5.2' },
        provider_settings: { anthropic_api_key: 'anthropic-key', gemini_api_key: '', request_timeout: '1',
                             openai_api_key: 'openai-key', openai_endpoint: 'https://example.test', openrouter_api_key: '' }
      }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'captain'))
      expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS').value).to eq('editor' => 'anthropic:claude-haiku-5-5')
      expect(InstallationConfig.find_by(name: 'CAPTAIN_LLM_PROVIDER_SETTINGS').value).to eq('anthropic_api_key' => 'anthropic-key')
      expect(InstallationConfig.where(name: Llm::Config::OWN_CONFIGS.values).to_h { |config| [config.name, config.value] })
        .to eq('CAPTAIN_OPEN_AI_API_KEY' => 'openai-key', 'CAPTAIN_OPEN_AI_ENDPOINT' => 'https://example.test', 'CAPTAIN_OPENROUTER_API_KEY' => nil)
      expect(Llm::Config.saved_providers).to contain_exactly('openai', 'anthropic')
      expect(Llm::FeatureRouter.resolve(feature: 'editor')).to include(provider: 'anthropic', source: :installation_default)
    end

    it 'clears a default when its field is submitted blank' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_MODELS').update!(value: { 'editor' => 'gpt-5.1' })

      patch '/super_admin/captain_models', params: { feature_models: { editor: '' } }

      expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS').value).to be_nil
      expect(Llm::FeatureRouter.resolve(feature: 'editor')).to include(model: 'gpt-6-luna', source: :default)
    end

    it 'rejects a model the feature cannot use and keeps the saved defaults' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_MODELS').update!(value: { 'editor' => 'gpt-5.1' })

      patch '/super_admin/captain_models', params: { feature_models: { editor: 'bedrock:amazon.nova-pro-v1:0' } }

      expect(flash[:alert]).to include('bedrock:amazon.nova-pro-v1:0 is not a model that editor can use')
      expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS').value).to eq('editor' => 'gpt-5.1')
    end

    it 'saves a reasoning effort per feature, shows it selected, and the router uses it' do
      patch '/super_admin/captain_models', params: { reasoning_efforts: { assistant: 'low', editor: '', unknown_feature: 'high' } }
      get '/super_admin/app_config?config=captain'
      assistant_select = Nokogiri::HTML(response.body).at_css('select[name="reasoning_efforts[assistant]"]')

      expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_REASONING_EFFORTS').value).to eq('assistant' => 'low')
      expect(assistant_select.css('option').map { |option| [option.text, option['value']] })
        .to eq([['Default: Off', ''], %w[Off none], %w[Low low], %w[Medium medium], %w[High high]])
      expect(assistant_select.at_css('option[selected]')['value']).to eq('low')
      expect(Llm::FeatureRouter.reasoning_effort(feature: 'assistant', model: 'gpt-5.2')).to eq(:low)
    end

    it 'rejects an unknown reasoning effort and saves nothing from that submission' do
      patch '/super_admin/captain_models', params: { feature_models: { editor: 'gpt-5.1' }, reasoning_efforts: { assistant: 'extreme' } }

      expect(flash[:alert]).to include('extreme is not a reasoning effort that assistant can use')
      expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS')&.value).to be_nil
    end

    it 'warns when the saved effort is not sent to the feature model' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_MODELS').update!(value: { 'editor' => 'anthropic:claude-haiku-5-5' })
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_REASONING_EFFORTS').update!(value: { 'editor' => 'none', 'assistant' => 'low' })

      get '/super_admin/app_config?config=captain'

      expect(response.body.scan('is not sent to').size).to eq(1)
      expect(response.body).to include('This effort is not sent to Claude Haiku 5.5, which runs at its own default.')
    end

    it 'warns when a saved default uses a provider without credentials' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_MODELS').update!(value: { 'editor' => 'xai:grok-4.7' })

      get '/super_admin/app_config?config=captain'

      expect(response.body).to include('xAI has no saved credentials')
    end

    it 'labels the blank reasoning option using the active model default and scopes feature inputs to allowed listed models' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_MODELS').update!(value: { 'assistant' => 'anthropic:claude-haiku-5-5' })

      get '/super_admin/app_config?config=captain'
      document = Nokogiri::HTML(response.body)
      assistant_select = document.at_css('select[name="reasoning_efforts[assistant]"]')
      language_input = document.at_css('input[name="feature_models[language_detection]"]')

      expect(assistant_select.at_css('option[value=""]').text).to eq('Default')
      expect(language_input['data-listed-models']).to eq('gpt-6-luna')
      expect(language_input['data-allow-registry']).to eq('true')
    end

    it 'locks structured provider and feature configs so raw provider keys are not exposed in installation configs' do
      patch '/super_admin/captain_models', params: {
        feature_models: { editor: 'anthropic:claude-haiku-5-5' },
        reasoning_efforts: { editor: 'low' },
        provider_settings: { anthropic_api_key: 'super-secret-anthropic-key' }
      }

      %w[CAPTAIN_LLM_PROVIDER_SETTINGS CAPTAIN_FEATURE_MODELS CAPTAIN_FEATURE_REASONING_EFFORTS].each do |name|
        expect(InstallationConfig.find_by(name: name)).to be_locked
      end

      get '/super_admin/installation_configs'

      expect(response).to have_http_status(:success)
      expect(response.body).not_to include('CAPTAIN_LLM_PROVIDER_SETTINGS', 'super-secret-anthropic-key')
    end

    it 'rejects invalid provider credentials and saves nothing from that submission' do
      allow(Llm::ProviderCredentialValidator).to receive(:validate_changes).and_return(
        Llm::ProviderCredentialValidator::Result.new(
          errors: ['Anthropic rejected these credentials. Check the credentials and try again.'],
          warnings: []
        )
      )

      patch '/super_admin/captain_models', params: {
        feature_models: { editor: 'anthropic:claude-haiku-5-5' },
        provider_settings: { anthropic_api_key: 'bad-key' }
      }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'captain'))
      expect(flash[:alert]).to eq('Anthropic rejected these credentials. Check the credentials and try again.')
      expect(InstallationConfig.find_by(name: 'CAPTAIN_LLM_PROVIDER_SETTINGS')).to be_nil
      expect(InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS')).to be_nil
    end

    it 'saves settings and surfaces warnings when provider verification hits a non-auth issue' do
      allow(Llm::ProviderCredentialValidator).to receive(:validate_changes).and_return(
        Llm::ProviderCredentialValidator::Result.new(
          errors: [],
          warnings: ['Anthropic could not be reached to verify credentials.']
        )
      )

      patch '/super_admin/captain_models', params: {
        provider_settings: { anthropic_api_key: 'ant-key' }
      }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'captain'))
      expect(flash[:alert]).to eq('Captain models updated, with warnings: Anthropic could not be reached to verify credentials.')
      expect(InstallationConfig.find_by(name: 'CAPTAIN_LLM_PROVIDER_SETTINGS').value).to eq('anthropic_api_key' => 'ant-key')
    end
  end
end
