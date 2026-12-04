require 'rails_helper'

RSpec.describe 'Public Articles API', type: :request do
  let!(:portal) { create(:portal, slug: 'test-portal', config: { allowed_locales: %w[en es] }, custom_domain: 'www.example.com') }

  describe 'GET /public/api/v1/portals/:slug/articles' do
    before do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      portal.account.enable_features!(:help_center, :help_center_embedding_search)
    end

    context 'with help_center_embedding_search feature' do
      it 'get all articles with searched text query using vector search if enabled' do
        allow(Article).to receive(:vector_search).and_return(Article.none)
        get "/hc/#{portal.slug}/en/articles.json", params: { query: 'funny' }
        expect(response).to have_http_status(:ok)
        expect(Article).to have_received(:vector_search)
      end

      it 'does not use vector search for whitespace-only queries' do
        allow(Article).to receive(:vector_search).and_return(Article.none)

        get "/hc/#{portal.slug}/en/articles.json", params: { query: '   ' }

        expect(response).to have_http_status(:ok)
        expect(Article).not_to have_received(:vector_search)
      end
    end
  end

  describe 'GET /public/api/v1/portals/:slug/articles/:slug article links' do
    let(:article) { create(:article, portal: portal, category: create(:category, portal: portal, locale: 'en'), content: content) }
    let(:links) { %w[https://partner.example.test/offer http://localhost:3000/app http://help.example.test/hc/other https://brand.example.test] }
    let(:content) { links.map { |url| "[link](#{url})" }.join(' ') }
    let(:link_rels) do
      Nokogiri::HTML5(response.body).css('a').select { |a| links.include?(a['href']) }.to_h { |a| [a['href'], a['rel']] }
    end

    around do |example|
      with_modified_env(FRONTEND_URL: 'http://localhost:3000', HELPCENTER_URL: 'http://help.example.test') { example.run }
    end

    before do
      allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
      portal.account.enable_features!(:help_center)
      GlobalConfig.clear_cache
      create(:installation_config, name: 'BRAND_URL', value: 'https://brand.example.test')
    end

    it 'marks links to other sites nofollow ugc on the shared help center domain' do
      portal.update!(custom_domain: nil)
      host! 'help.example.test'
      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:success)
      expect(link_rels).to eq(
        'https://partner.example.test/offer' => 'nofollow ugc',
        'http://localhost:3000/app' => nil,
        'http://help.example.test/hc/other' => nil,
        'https://brand.example.test' => nil
      )
    end

    it 'keeps links followed on portals with a custom domain' do
      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:success)
      expect(link_rels.values).to all(be_nil)
    end
  end
end
