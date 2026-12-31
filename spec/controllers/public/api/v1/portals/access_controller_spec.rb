require 'rails_helper'

RSpec.describe 'Public Portal Access', type: :request do
  let!(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:portal) do
    create(:portal, account: account, slug: 'test-portal', config: { allowed_locales: %w[en] }, custom_domain: 'www.example.com')
  end
  let!(:category) { create(:category, portal: portal, account_id: account.id, locale: 'en', slug: 'category_slug') }
  let!(:article) { create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id) }
  let(:password) { 'opensesame1' }
  let(:html_headers) { { 'Accept' => 'text/html' } }

  before do
    ENV['HELPCENTER_URL'] = ENV.fetch('FRONTEND_URL', nil)
  end

  context 'when the portal is public' do
    it 'serves pages without a password' do
      get "/hc/#{portal.slug}/en", headers: html_headers

      expect(response).to have_http_status(:success)
      expect(response.headers['X-Robots-Tag']).to be_nil
    end

    it 'redirects unlock attempts to the portal home' do
      post "/hc/#{portal.slug}/unlock", params: { password: password }

      expect(response).to redirect_to("/hc/#{portal.slug}")
    end
  end

  context 'when the account is suspended' do
    before { account.update!(status: :suspended) }

    it 'blocks all public portal content without rendering the portal layout' do
      paths = ["/hc/#{portal.slug}", "/hc/#{portal.slug}/en", "/hc/#{portal.slug}/en/search?query=MyText",
               "/hc/#{portal.slug}/en/articles.json", "/hc/#{portal.slug}/en/categories.json",
               "/hc/#{portal.slug}/en/categories/#{category.slug}", "/hc/#{portal.slug}/sitemap.xml",
               "/hc/#{portal.slug}/articles/#{article.slug}", "/hc/#{portal.slug}/articles/#{article.slug}.md",
               "/hc/#{portal.slug}/articles/#{article.slug}.png"]

      with_modified_env FRONTEND_URL: 'https://app.chatwoot.com', HELPCENTER_URL: 'https://chatwoot.help' do
        %w[app.chatwoot.com chatwoot.help].each do |host|
          paths.each do |path|
            get "https://#{host}#{path}"

            expect(response).to have_http_status(:not_found), "expected #{host}#{path} to be blocked"
            expect(response.body).to be_empty
            expect(response.headers['Cache-Control']).to eq('no-store')
          end
        end
      end
    end

    it 'blocks password unlock and resumes serving after reactivation' do
      portal.update!(config: { visibility: 'private_with_password' }, password: password)
      post "/hc/#{portal.slug}/unlock", params: { password: password }
      expect(response).to have_http_status(:not_found)

      account.update!(status: :active)
      post "/hc/#{portal.slug}/unlock", params: { password: password }
      expect(response).to redirect_to("/hc/#{portal.slug}")
    end

    it 'blocks the custom-domain root and requests using another active portal slug' do
      public_portal = create(:portal)
      host! portal.custom_domain

      get '/'
      expect(response).to have_http_status(:not_found)
      expect(response.headers['Cache-Control']).to eq('no-store')

      get "/hc/#{public_portal.slug}/en"
      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end
  end

  context 'when the portal is password protected' do
    before { portal.update!(config: { visibility: 'private_with_password' }, password: password) }

    it 'shows the password page instead of the portal home' do
      get "/hc/#{portal.slug}/en", headers: html_headers

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to include(I18n.t('public_portal.password.title'))
      expect(response.body).not_to include(category.name)
    end

    it 'shows the password page instead of an article' do
      get "/hc/#{portal.slug}/articles/#{article.slug}", headers: html_headers

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include(article.title)
    end

    it 'does not reveal whether an article exists' do
      get "/hc/#{portal.slug}/articles/missing-article", headers: html_headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns an empty unauthorized response for non-HTML requests' do
      ["/hc/#{portal.slug}/en/articles.json", "/hc/#{portal.slug}/en/categories.json", "/hc/#{portal.slug}/sitemap.xml",
       "/hc/#{portal.slug}/articles/#{article.slug}.md", "/hc/#{portal.slug}/articles/#{article.slug}.png"].each do |path|
        get path

        expect(response).to have_http_status(:unauthorized), "expected #{path} to be unauthorized"
        expect(response.body).to be_empty
      end
    end

    it 'does not count article views while locked' do
      expect { get "/hc/#{portal.slug}/articles/#{article.slug}.png" }.not_to(change { article.reload.views })
    end

    it 'keeps protected pages out of search engines and caches' do
      get "/hc/#{portal.slug}/en", headers: html_headers

      expect(response.headers['X-Robots-Tag']).to eq('noindex, nofollow')
      expect(response.headers['Cache-Control']).to eq('no-store')
    end

    it 'loads analytics only after the portal is unlocked' do
      portal.update!(config: { analytics: { ga4_measurement_id: 'G-LOCKED12345' } })

      get "/hc/#{portal.slug}/en", headers: html_headers
      expect(response.body).not_to include('G-LOCKED12345')

      post "/hc/#{portal.slug}/unlock", params: { password: 'wrong-password' }, headers: html_headers
      expect(response.body).not_to include('G-LOCKED12345')

      post "/hc/#{portal.slug}/unlock", params: { password: password }
      get "/hc/#{portal.slug}/en", headers: html_headers
      expect(response.body).to include('G-LOCKED12345')
    end

    it 'rejects a wrong password' do
      post "/hc/#{portal.slug}/unlock", params: { password: 'wrong-password', return_to: "/hc/#{portal.slug}/en" }, headers: html_headers

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include(I18n.t('public_portal.password.invalid'))

      get "/hc/#{portal.slug}/en", headers: html_headers
      expect(response).to have_http_status(:unauthorized)
    end

    it 'unlocks the portal with the right password and returns to the requested page' do
      post "/hc/#{portal.slug}/unlock", params: { password: password, return_to: "/hc/#{portal.slug}/articles/#{article.slug}" }

      expect(response).to redirect_to("/hc/#{portal.slug}/articles/#{article.slug}")

      get "/hc/#{portal.slug}/articles/#{article.slug}", headers: html_headers
      expect(response).to have_http_status(:success)
      expect(response.body).to include(article.title)

      get "/hc/#{portal.slug}/en/articles.json"
      expect(response).to have_http_status(:success)
    end

    it 'ignores return paths outside the portal' do
      ['https://evil.example/phish', '//evil.example', '/app/login', "/hc/#{portal.slug}-other/en"].each do |return_to|
        post "/hc/#{portal.slug}/unlock", params: { password: password, return_to: return_to }

        expect(response).to redirect_to("/hc/#{portal.slug}")
      end
    end

    it 'signs visitors out when the password changes' do
      post "/hc/#{portal.slug}/unlock", params: { password: password }
      portal.update!(password: 'another-secret')

      get "/hc/#{portal.slug}/en", headers: html_headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'asks for the password again after the access period' do
      post "/hc/#{portal.slug}/unlock", params: { password: password }

      travel_to((Portal::ACCESS_DURATION + 1.hour).from_now) do
        get "/hc/#{portal.slug}/en", headers: html_headers

        expect(response).to have_http_status(:unauthorized)
      end
    end

    it 'does not unlock other password protected portals' do
      other_portal = create(:portal, account: account, slug: 'other-portal', config: { visibility: 'private_with_password' }, password: password)
      post "/hc/#{portal.slug}/unlock", params: { password: password }

      get "/hc/#{other_portal.slug}/en", headers: html_headers

      expect(response).to have_http_status(:unauthorized)
    end

    it 'cannot be reached through its custom domain with a public portal slug' do
      public_portal = create(:portal, account: account, slug: 'public-portal')

      get "/hc/#{public_portal.slug}/en", headers: html_headers
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include(category.name)

      get "/hc/#{public_portal.slug}/articles/#{article.slug}", headers: html_headers
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include(article.title)

      get "/hc/#{public_portal.slug}/en/articles.json"
      expect(response).to have_http_status(:unauthorized)
    end

    it 'redirects the custom domain home page to the gated portal route' do
      get '/'

      expect(response).to redirect_to("http://www.example.com/hc/#{portal.slug}")
    end
  end
end
