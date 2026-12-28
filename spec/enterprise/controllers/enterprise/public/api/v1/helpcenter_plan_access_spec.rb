require 'rails_helper'

RSpec.describe 'Public Help Center Access', type: :request do
  let(:plan_name) { 'Startups' }
  let!(:account) { create(:account, custom_attributes: { 'plan_name' => plan_name }) }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:portal) { create(:portal, account: account, custom_domain: 'docs-helpcenter.example.com') }
  let!(:category) { create(:category, portal: portal, account: account, locale: 'en', slug: 'category-slug') }
  let!(:article) { create(:article, category: category, portal: portal, account: account, author: agent, status: :published) }

  around do |example|
    with_modified_env FRONTEND_URL: 'https://app.chatwoot.com', HELPCENTER_URL: 'https://chatwoot.help' do
      previous_deployment_env = InstallationConfig.find_by(name: 'DEPLOYMENT_ENV')&.value
      InstallationConfig.where(name: 'DEPLOYMENT_ENV').first_or_initialize.update!(value: 'cloud')

      example.run
    ensure
      config = InstallationConfig.where(name: 'DEPLOYMENT_ENV').first_or_initialize
      previous_deployment_env.present? ? config.update!(value: previous_deployment_env) : config.destroy!
      host! 'www.example.com'
    end
  end

  it 'blocks chatwoot-hosted portal pages when the help center feature is disabled' do
    account.disable_features!(:help_center)
    host! 'chatwoot.help'

    get "/hc/#{portal.slug}/en"

    expect(response).to have_http_status(:payment_required)
    expect(response.body).to include('Help Center Unavailable')
  end

  it 'suppresses Google tags on shared Cloud hosts but keeps them on a custom domain' do
    account.enable_features!(:help_center)
    analytics = { gtm_container_id: 'GTM-TEST123', ga4_measurement_id: 'G-TEST123', meta_pixel_id: '123456789' }
    portal.update!(custom_domain: 'mychatwoot.com', config: { analytics: analytics })

    %w[app.chatwoot.com chatwoot.help].each do |host|
      get "https://#{host}/hc/#{portal.slug}/en"

      expect(response.body).to include("fbq('init', '123456789')")
      expect(response.body).not_to include('googletagmanager.com', 'GTM-TEST123', 'G-TEST123')
    end

    get "https://#{portal.custom_domain}/hc/#{portal.slug}/en"

    expect(response.body).to include('gtm.js', 'ns.html?id=GTM-TEST123', 'gtag/js?id=G-TEST123')
  end

  context 'when the account is on the default plan' do
    let(:plan_name) { 'Hacker' }

    it 'still allows access if the feature flag is enabled' do
      account.enable_features!(:help_center)
      host! portal.custom_domain

      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:ok)
    end
  end
end
