require 'rails_helper'

RSpec.describe 'Enterprise Super Admin Application Config API', type: :request do
  let(:super_admin) { create(:super_admin) }

  before do
    allow(ChatwootHub).to receive(:pricing_plan).and_return('enterprise')
    sign_in(super_admin, scope: :super_admin)
  end

  it 'renders the Enterprise-owned Shopify app handle configuration' do
    get '/super_admin/app_config?config=shopify'

    expect(response).to have_http_status(:success)
    expect(response.body).to include('Shopify App Handle')
    expect(response.body).to include('The app handle used in Shopify Admin App Pricing URLs')
  end

  %w[enterprise community].each do |plan|
    it "exposes and saves the shared OpenRouter settings on the #{plan} config path" do
      allow(ChatwootHub).to receive(:pricing_plan).and_return(plan)
      get '/super_admin/app_config?config=captain'

      expect(response).to have_http_status(:success)
      expect(response.body).to include('OpenRouter API Key', 'OpenRouter Decision Model Endpoint')

      post '/super_admin/app_config?config=captain', params: {
        app_config: { CAPTAIN_OPENROUTER_API_KEY: 'openrouter-test-key',
                      CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT: 'https://openrouter.ai/api' }
      }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'captain'))
      expect(GlobalConfig.get_value('CAPTAIN_OPENROUTER_API_KEY')).to eq('openrouter-test-key')
      expect(GlobalConfig.get_value('CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT')).to eq('https://openrouter.ai/api')
    end
  end

  it 'saves Shopify configuration with an unset or valid app handle' do
    post '/super_admin/app_config?config=shopify',
         params: { app_config: { ENABLE_SHOPIFY_INTEGRATION: 'false', SHOPIFY_APP_HANDLE: '' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'shopify'))

    post '/super_admin/app_config?config=shopify',
         params: { app_config: { SHOPIFY_APP_HANDLE: 'chatwoot' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'shopify'))
    expect(GlobalConfig.get('SHOPIFY_APP_HANDLE')['SHOPIFY_APP_HANDLE']).to eq('chatwoot')
  end

  it 'asks admins to restart web and worker processes for a config that is read at boot' do
    post '/super_admin/app_config?config=internal', params: { app_config: { OTEL_PROVIDER: 'langfuse' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'internal'))
    expect(flash[:success]).to include('Restart Chatwoot web and worker processes')
    expect(flash[:notice]).to be_blank
  end

  it 'saves the device verification toggle from the internal config section' do
    post '/super_admin/app_config?config=internal',
         params: { app_config: { DEVICE_VERIFICATION_ENABLED: 'true' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'internal'))
    expect(GlobalConfig.get('DEVICE_VERIFICATION_ENABLED')['DEVICE_VERIFICATION_ENABLED']).to be(true)
  end

  it 'rejects an invalid Shopify app handle configuration' do
    expect do
      post '/super_admin/app_config?config=shopify',
           params: { app_config: { SHOPIFY_APP_HANDLE: 'Chatwoot App' } }
    end.not_to(change { InstallationConfig.find_by(name: 'SHOPIFY_APP_HANDLE')&.value })

    expect(response).to redirect_to(super_admin_app_config_path(config: 'shopify'))
    expect(flash[:alert]).to include('SHOPIFY_APP_HANDLE must contain only lowercase letters, numbers, and hyphens')
  end

  describe 'DPA signing URL' do
    let(:config_name) { 'CHATWOOT_DPA_SIGNING_URL' }
    let(:signing_url) { 'https://app.hellosign.com/s/example' }

    it 'saves the HelloSign URL and allows it to be cleared' do
      post '/super_admin/app_config?config=internal', params: { app_config: { config_name => signing_url } }

      config = InstallationConfig.find_by!(name: config_name)
      expect(config.value).to eq(signing_url)

      post '/super_admin/app_config?config=internal', params: { app_config: { config_name => '' } }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'internal'))
      expect(config.reload.value).to eq('')
    end

    {
      'a missing scheme' => 'app.hellosign.com/s/example',
      'a non-HTTPS scheme' => 'http://app.hellosign.com/s/example',
      'a different host' => 'https://example.com/s/example',
      'an invalid URL' => 'https://app.hellosign.com/s/invalid example'
    }.each do |description, invalid_url|
      it "rejects #{description} and keeps the saved signing URL" do
        config = InstallationConfig.create!(name: config_name, value: signing_url)

        post '/super_admin/app_config?config=internal', params: { app_config: { config_name => invalid_url } }

        expect(response).to redirect_to(super_admin_app_config_path(config: 'internal'))
        expect(flash[:alert]).to eq('DPA Signing URL must be an HTTPS link to app.hellosign.com.')
        expect(config.reload.value).to eq(signing_url)
      end
    end
  end

  describe 'billing help' do
    let(:config_name) { 'BILLING_HELP' }
    let(:billing_help) { { en: 'Meet **Jane Doe**.', pt_BR: 'Conheça a **Jane Doe**.' }.to_json }

    it 'refreshes Billing Help and keeps the unchanged DPA signing URL cached' do
      signing_url = 'https://app.hellosign.com/s/example'
      dpa_setting = InstallationConfig.create!(name: 'CHATWOOT_DPA_SIGNING_URL', value: signing_url)
      InstallationConfig.create!(name: config_name, value: { en: 'Previous content' }.to_json)
      GlobalConfig.get(dpa_setting.name, config_name)

      post '/super_admin/app_config?config=internal',
           params: { app_config: { dpa_setting.name => signing_url, config_name => billing_help } }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'internal'))
      expect(GlobalConfig.get_value(config_name)).to eq(billing_help)

      expect(InstallationConfig).not_to receive(:find_by)
      expect(GlobalConfig.get_value(dpa_setting.name)).to eq(signing_url)
    end

    it 'saves markdown by locale and allows it to be cleared' do
      post '/super_admin/app_config?config=internal', params: { app_config: { config_name => billing_help } }

      config = InstallationConfig.find_by!(name: config_name)
      expect(config.value).to eq(billing_help)

      post '/super_admin/app_config?config=internal', params: { app_config: { config_name => '' } }

      expect(config.reload.value).to eq('')
    end

    {
      'malformed JSON' => '{"en": "Meet Jane"',
      'a JSON array' => '["Meet Jane"]',
      'a non-string value' => { en: { text: 'Meet Jane' } }.to_json
    }.each do |description, invalid_value|
      it "rejects #{description} and keeps the saved value" do
        config = InstallationConfig.create!(name: config_name, value: billing_help)

        post '/super_admin/app_config?config=internal', params: { app_config: { config_name => invalid_value } }

        expect(flash[:alert]).to eq('Billing Help must be a JSON object of markdown by locale, e.g. {"en": "..."}.')
        expect(config.reload.value).to eq(billing_help)
      end
    end
  end
end
