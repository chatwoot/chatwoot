require 'rails_helper'

RSpec.describe 'Google tags on Help Center portals', type: :request do
  let!(:portal) do
    create(:portal, custom_domain: 'help.customer.example',
                    config: { analytics: { gtm_container_id: 'GTM-PORTAL123', ga4_measurement_id: 'G-PORTAL123', meta_pixel_id: '123456789' } })
  end
  let!(:article) { create(:article, portal: portal, account: portal.account) }
  let(:installation_domains) { %w[app.chatwoot.com chatwoot.help] }
  let(:cloud) { true }

  before do
    portal.account.enable_features!('help_center')
    create(:installation_config, name: 'BRAND_URL', value: 'https://www.chatwoot.com')
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(cloud)
  end

  around do |example|
    with_modified_env FRONTEND_URL: 'https://app.chatwoot.com', HELPCENTER_URL: 'https://chatwoot.help' do
      example.run
    end
  end

  def expect_google_tags
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Google Tag Manager', 'GTM-PORTAL123', 'G-PORTAL123', 'googletagmanager.com/ns.html')
  end

  def expect_no_google_tags
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('GTM-PORTAL123', 'G-PORTAL123', 'googletagmanager.com')
  end

  %w[classic documentation].each do |layout|
    context "with the #{layout} layout" do
      before { portal.update!(config: portal.config.merge('layout' => layout)) }

      it 'renders both Google tags and GTM noscript on the configured custom domain' do
        host! portal.custom_domain

        get '/'
        expect_google_tags

        get "/hc/#{portal.slug}/articles/#{article.slug}"
        expect_google_tags
      end

      it 'does not render Google tags on shared Chatwoot domains even when a custom domain is configured' do
        installation_domains.each do |host|
          host! host
          get "/hc/#{portal.slug}/en"
          expect_no_google_tags
          expect(response.body).to include('123456789', 'Meta Pixel')
        end
      end

      it 'does not render Google tags for a portal without a custom domain' do
        portal.update!(custom_domain: nil)
        host! 'chatwoot.help'

        get "/hc/#{portal.slug}/articles/#{article.slug}"
        expect_no_google_tags
      end
    end
  end

  it 'rejects Chatwoot domain families even if stored as a custom domain' do
    %w[chatwoot.com app.chatwoot.com www.chatwoot.com chatwoot.help docs.chatwoot.help].each do |host|
      portal.update!(custom_domain: host)
      host! host

      get "/hc/#{portal.slug}/en"
      expect_no_google_tags
    end
  end

  it 'allows a legitimate custom hostname containing the Chatwoot name as a non-domain suffix' do
    portal.update!(custom_domain: 'chatwoot.com.customer.example')
    host! portal.custom_domain

    get "/hc/#{portal.slug}/en"
    expect_google_tags
  end

  context 'when self-hosted' do
    let(:cloud) { false }

    it 'preserves Google tags on self-hosted installations without a custom domain' do
      with_modified_env FRONTEND_URL: 'https://support.my-installation.example', HELPCENTER_URL: 'https://support.my-installation.example' do
        host! 'support.my-installation.example'
        portal.update!(custom_domain: nil)

        get "/hc/#{portal.slug}/en"
        expect_google_tags

        portal.update!(custom_domain: 'help.customer.example')
        get "/hc/#{portal.slug}/en"
        expect_google_tags

        host! portal.custom_domain
        get "/hc/#{portal.slug}/en"
        expect_google_tags
      end
    end

    it 'does not apply the Cloud host restriction to a self-hosted default hostname' do
      portal.update!(custom_domain: nil)
      host! 'app.chatwoot.com'

      get "/hc/#{portal.slug}/en"
      expect_google_tags
    end
  end
end
