require 'rails_helper'

RSpec.describe 'Public Articles API', type: :request do
  let!(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let!(:portal) { create(:portal, slug: 'test-portal', config: { allowed_locales: %w[en es], layout: 'classic' }, custom_domain: 'www.example.com') }
  let!(:category) { create(:category, name: 'category', portal: portal, account_id: account.id, locale: 'en', slug: 'category_slug') }
  let!(:category_2) { create(:category, name: 'category', portal: portal, account_id: account.id, locale: 'es', slug: 'category_slug') }
  let!(:article) do
    create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id,
                     content: 'This is a *test* content with ^markdown^', views: 0)
  end

  let!(:translated_article) do
    create(:article, category: category_2, portal: portal, author: agent, associated_article_id: article.id, views: 5)
  end

  around do |example|
    with_modified_env(HELPCENTER_URL: ENV.fetch('FRONTEND_URL', nil)) { example.run }
  end

  before do
    create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id, views: 15)
    create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id, views: 1)
    create(:article, category: category_2, portal: portal, account_id: account.id, author_id: agent.id, views: 4)
    create(:article, category: category_2, portal: portal, account_id: account.id, author_id: agent.id, status: :draft)
  end

  describe 'GET /public/api/v1/portals/:slug/articles' do
    it 'Fetch all articles in the portal' do
      get "/hc/#{portal.slug}/#{category.locale}/categories/#{category.slug}/articles"
      expect(response).to have_http_status(:success)
    end

    describe 'canonical URL' do
      %w[classic documentation].each do |layout|
        context "with the #{layout} layout" do
          before { portal.update!(config: portal.config.merge('layout' => layout)) }

          it 'uses the public portal article-list route without query parameters' do
            get "/hc/#{portal.slug}/en/articles.html", params: {
              theme: 'dark', utm_source: 'newsletter', gclid: 'click', unrelated: 'ignored'
            }

            expect(response).to have_http_status(:success)
            page = Nokogiri::HTML5(response.body)
            canonical_urls = page.css('head link[rel="canonical"]').map { |link| link['href'] }
            expect(canonical_urls).to eq(["https://www.example.com/hc/#{portal.slug}/en/articles"])
            content = page.at_css('main').text.squish

            get canonical_urls.first

            expect(response).to have_http_status(:success)
            expect(Nokogiri::HTML5(response.body).at_css('main').text.squish).to eq(content)
          end

          it 'points the category article list to the locale article list it duplicates' do
            path = "/hc/#{portal.slug}/en/categories/#{category.slug}/articles"
            get "#{path}/", params: {
              theme: 'dark', utm_source: 'newsletter', gclid: 'click', unrelated: 'ignored'
            }

            expect(response).to have_http_status(:success)
            page = Nokogiri::HTML5(response.body)
            canonical_urls = page.css('head link[rel="canonical"]').map { |link| link['href'] }
            expect(canonical_urls).to eq(["https://www.example.com/hc/#{portal.slug}/en/articles"])
            content = page.at_css('main').text.squish

            get canonical_urls.first

            expect(response).to have_http_status(:success)
            expect(Nokogiri::HTML5(response.body).at_css('main').text.squish).to eq(content)
          end

          it 'does not canonicalize API-filtered article lists' do
            get "/hc/#{portal.slug}/en/articles", params: { status: 'draft', sort: 'views', page: 2, per_page: 1 }

            expect(response).to have_http_status(:success)
            expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
          end
        end
      end

      it 'omits canonical links when the portal is hidden from search' do
        portal.update!(config: portal.config.merge('disable_search_indexing' => true))

        get "/hc/#{portal.slug}/en/articles"

        expect(response).to have_http_status(:success)
        expect(response.headers['X-Robots-Tag']).to eq('noindex')
        expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
      end

      it 'omits canonical links from plain article list embeds' do
        get "/hc/#{portal.slug}/en/articles", params: { show_plain_layout: true }

        expect(response).to have_http_status(:success)
        expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
      end
    end

    it 'Fetches only the published articles in the portal' do
      get "/hc/#{portal.slug}/#{category_2.locale}/categories/#{category.slug}/articles.json"
      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.length).to eq(2)
    end

    it 'preserves status filtering on the JSON API' do
      get "/hc/#{portal.slug}/en/articles.json", params: { status: 'draft' }

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['payload']).to be_empty
    end

    it 'get all articles with searched text query' do
      long_content = ([('intro ' * 30).strip, 'funny', ('tail ' * 30).strip].join(' ')).strip
      create(:article,
             account_id: account.id,
             portal: portal,
             category: category,
             author_id: agent.id,
             content: long_content)

      get "/hc/#{portal.slug}/#{category.locale}/categories/#{category.slug}/articles.json", params: { query: 'funny' }
      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.length).to eq(1)
      expect(response_data[0].keys).to match_array(%i[id category_id title content link])
      expect(response_data[0][:content]).to include('funny')
      expect(response_data[0][:content].length).to be < long_content.length
    end

    it 'limits search results to the current locale' do
      create(:article,
             account_id: account.id,
             portal: portal,
             category: category,
             author_id: agent.id,
             title: 'English locale result',
             content: 'shared-search-term in english')
      create(:article,
             account_id: account.id,
             portal: portal,
             category: category_2,
             author_id: agent.id,
             title: 'Spanish locale result',
             content: 'shared-search-term in spanish')

      get "/hc/#{portal.slug}/#{category.locale}/articles.json", params: { query: 'shared-search-term' }

      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.pluck(:title)).to eq(['English locale result'])
    end

    it 'treats whitespace-only queries as empty searches' do
      get "/hc/#{portal.slug}/#{category.locale}/articles.json", params: { query: '   ' }

      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.length).to eq(3)
      expect(response_data.first).to include(:description, :slug, :portal)
    end

    it 'get all popular articles if sort params is passed' do
      get "/hc/#{portal.slug}/#{category.locale}/articles.json", params: { sort: 'views' }

      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.length).to eq(3)
      expect(response_data[0][:views]).to eq(15)
      expect(response_data[1][:views]).to eq(1)
      expect(response_data.last[:id]).to eq(article.id)
    end

    it 'limits results based on per_page parameter' do
      get "/hc/#{portal.slug}/#{category.locale}/articles.json", params: { per_page: 2 }

      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.length).to eq(2)
      # Only count articles in the current locale (category.locale is 'en')
      expect(JSON.parse(response.body, symbolize_names: true)[:meta][:articles_count]).to eq(3)
    end

    it 'returns articles count from all locales when locale parameter is not present' do
      get "/hc/#{portal.slug}/articles.json"

      expect(response).to have_http_status(:success)
      expect(JSON.parse(response.body, symbolize_names: true)[:meta][:articles_count]).to eq(5)
    end

    it 'excludes unpublished translations from associated articles' do
      draft_translation = create(:article, locale: 'fr', portal: portal, author: agent, associated_article_id: article.id,
                                           status: :draft, content: 'Unreleased pricing')

      get "/hc/#{portal.slug}/#{category.locale}/articles.json"

      expect(response).to have_http_status(:success)
      payload = JSON.parse(response.body, symbolize_names: true)[:payload]
      associated_ids = payload.find { |entry| entry[:id] == article.id }[:associated_articles].pluck(:id)
      expect(associated_ids).to eq([translated_article.id])
      expect(response.body).not_to include(draft_translation.content)
    end

    it 'uses default items per page if per_page is less than 1' do
      get "/hc/#{portal.slug}/#{category.locale}/articles.json", params: { per_page: 0 }

      expect(response).to have_http_status(:success)
      response_data = JSON.parse(response.body, symbolize_names: true)[:payload]
      expect(response_data.length).to eq(3)
    end
  end

  describe 'GET /public/api/v1/portals/:slug/articles/:id' do
    it 'Fetch article with the id' do
      get "/hc/#{portal.slug}/articles/#{article.slug}"
      expect(response).to have_http_status(:success)
      expect(response.body).to include(ChatwootMarkdownRenderer.new(article.content).render_article)
      expect(article.reload.views).to eq 0 # View count should not increment on show
    end

    describe 'canonical URL' do
      %w[classic documentation].each do |layout|
        it "keeps the translated article URL without trailing slashes or query strings in the #{layout} layout" do
          portal.update!(config: portal.config.merge('layout' => layout))
          path = "/hc/#{portal.slug}/articles/#{translated_article.slug}"

          get "#{path}/", params: { query: 'canales', page: 2, theme: 'dark', utm_source: 'newsletter', unrelated: 'ignored' }

          expect(response).to have_http_status(:ok)
          page = Nokogiri::HTML5(response.body)
          canonical_urls = page.css('head link[rel="canonical"]').map { |link| link['href'] }
          expect(canonical_urls).to eq(["https://www.example.com#{path}"])
          content = page.at_css('main').text.squish

          get canonical_urls.first

          expect(response).to have_http_status(:ok)
          expect(Nokogiri::HTML5(response.body).at_css('main').text.squish).to eq(content)
        end
      end
    end

    describe 'page metadata' do
      let(:article_path) { "/hc/#{portal.slug}/articles/#{translated_article.slug}" }
      let(:page_head) { Nokogiri::HTML5(response.body).at_css('head') }
      let(:metadata) { page_head.css('meta').to_h { |tag| [tag['property'] || tag['name'], tag['content']] } }

      %w[classic documentation].each do |layout|
        context "with the #{layout} layout" do
          before do
            portal.update!(config: portal.config.merge('layout' => layout,
                                                       'locale_translations' => { 'es' => { 'page_title' => 'Centro de ayuda' } }))
          end

          it 'uses the localized article title and summary when SEO overrides are absent' do
            translated_article.update!(title: 'Configurar <canales> & opciones', description: 'Pasos para configurar & revisar.')
            create(:installation_config, name: 'OG_IMAGE_CDN_URL', value: 'https://cdn.example.com')

            get article_path

            expect(response).to have_http_status(:ok)
            expect(page_head.at_css('title').text).to eq("#{translated_article.title} | Centro de ayuda")
            expect(metadata).to include(
              'title' => translated_article.title, 'og:title' => translated_article.title, 'twitter:title' => translated_article.title,
              'description' => translated_article.description, 'og:description' => translated_article.description,
              'twitter:description' => translated_article.description, 'og:type' => 'article'
            )
            expect(metadata['og:image']).to start_with('https://cdn.example.com/og?')
            expect(metadata['twitter:image']).to eq(metadata['og:image'])
            canonical_url = page_head.at_css('link[rel="canonical"]')['href']
            expect(canonical_url).to be_present
            expect(metadata).to include('og:url' => canonical_url, 'twitter:url' => canonical_url)
          end

          it 'preserves authored SEO overrides' do
            translated_article.update!(meta: { 'title' => 'Título para búsqueda', 'description' => 'Descripción para búsqueda' })

            get article_path

            expect(response).to have_http_status(:ok)
            expect(metadata).to include(
              'og:title' => 'Título para búsqueda', 'twitter:title' => 'Título para búsqueda',
              'description' => 'Descripción para búsqueda', 'og:description' => 'Descripción para búsqueda',
              'twitter:description' => 'Descripción para búsqueda'
            )
          end

          it 'keeps canonical and social URLs for a public article with a draft display locale' do
            portal.update!(config: portal.config.merge('draft_locales' => ['es']))
            path = "/hc/#{portal.slug}/articles/#{article.slug}"

            get path, params: { locale: 'es' }

            expect(response).to have_http_status(:ok)
            expect(Nokogiri::HTML5(response.body).at_css('html')['lang']).to eq('es')
            canonical_url = "https://www.example.com#{path}"
            expect(page_head.css('link[rel="canonical"]').map { |link| link['href'] }).to eq([canonical_url])
            expect(metadata).to include('og:url' => canonical_url, 'twitter:url' => canonical_url)
          end

          it 'omits canonical and social URLs for a draft-locale article with a public display locale' do
            portal.update!(config: portal.config.merge('draft_locales' => ['es']))

            get article_path, params: { locale: 'en' }

            expect(response).to have_http_status(:ok)
            expect(page_head.css('link[rel="canonical"]')).to be_empty
            expect(metadata.keys).not_to include('og:url', 'twitter:url')
          end

          it 'uses a short plain-text Markdown excerpt when the summary is absent' do
            content = "## Pasos\n\nConfigura **canales** con un [enlace](https://example.test). #{'Sigue los pasos. ' * 20}"
            translated_article.update!(description: nil, content: content)

            get article_path

            expect(response).to have_http_status(:ok)
            description = metadata['description']
            expect(description).to start_with('Pasos Configura canales con un enlace.')
            expect(description.length).to be <= 160
            expect(description).not_to include('**', 'https://example.test')
            expect(metadata).to include('og:description' => description, 'twitter:description' => description)
          end

          it 'keeps the title and omits descriptions in a blank draft preview' do
            translated_article.update!(status: :draft, description: nil, content: nil, meta: { 'title' => ' ', 'description' => ' ' })

            get article_path, params: { preview_token: translated_article.preview_token }

            expect(response).to have_http_status(:ok)
            expect(metadata).to include('og:title' => translated_article.title, 'twitter:title' => translated_article.title)
            expect(metadata.keys).not_to include('description', 'og:description', 'twitter:description')
            expect(page_head.css('link[rel="canonical"]')).to be_empty
          end
        end
      end
    end

    %i[draft archived].each do |status|
      it "returns not found for a #{status} article without a preview token" do
        unpublished_article = create(:article, category: category, status: status, portal: portal, author: agent)

        get "/hc/#{portal.slug}/articles/#{unpublished_article.slug}"
        expect(response).to have_http_status(:not_found)
        expect(response.body).to include(I18n.t('public_portal.404.title'))

        get "/hc/#{portal.slug}/articles/#{unpublished_article.slug}.json"
        expect(response).to have_http_status(:not_found)
      end

      it "renders a #{status} article with its preview token" do
        unpublished_article = create(:article, category: category, status: status, portal: portal, author: agent, content: 'Unreleased content')

        get "/hc/#{portal.slug}/articles/#{unpublished_article.slug}", params: { preview_token: unpublished_article.preview_token }

        expect(response).to have_http_status(:success)
        expect(response.body).to include('Unreleased content')
      end
    end

    it 'returns not found for a preview token of an article in another portal' do
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)
      foreign_article = create(:article, status: :draft)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}", params: { preview_token: foreign_article.preview_token }

      expect(response).to have_http_status(:not_found)
    end

    it 'returns not found for a preview token used on another article URL' do
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)
      other_draft = create(:article, category: category, status: :draft, portal: portal, author: agent)

      get "/hc/#{portal.slug}/articles/#{other_draft.slug}", params: { preview_token: draft_article.preview_token }

      expect(response).to have_http_status(:not_found)
    end

    it 'returns not found when the preview token has expired' do
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)
      preview_token = draft_article.preview_token

      travel(Article::PREVIEW_TOKEN_EXPIRY + 1.minute) do
        get "/hc/#{portal.slug}/articles/#{draft_article.slug}", params: { preview_token: preview_token }
      end

      expect(response).to have_http_status(:not_found)
    end

    it 'skips portal analytics on a preview of an unpublished article' do
      portal.update!(config: portal.config.merge('analytics' => { 'ga4_measurement_id' => 'G-TEST123' }))
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}", params: { preview_token: draft_article.preview_token }
      expect(response.body).not_to include('G-TEST123')

      get "/hc/#{portal.slug}/articles/#{article.slug}"
      expect(response.body).to include('G-TEST123')
    end

    it 'skips portal analytics on a preview link after the article is published' do
      portal.update!(config: portal.config.merge('analytics' => { 'ga4_measurement_id' => 'G-TEST123' }))

      get "/hc/#{portal.slug}/articles/#{article.slug}", params: { preview_token: article.preview_token }

      expect(response.body).not_to include('G-TEST123')
      expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
    end

    it 'treats a published article with an invalid preview token as a normal public page' do
      portal.update!(config: portal.config.merge('analytics' => { 'ga4_measurement_id' => 'G-TEST123' }))
      other_draft = create(:article, category: category, status: :draft, portal: portal, author: agent)

      ['junk', other_draft.preview_token].each do |preview_token|
        get "/hc/#{portal.slug}/articles/#{article.slug}", params: { preview_token: preview_token }

        expect(response.body).to include('G-TEST123')
        expect(response.headers['X-Robots-Tag']).to be_nil
      end
    end

    it 'marks a preview of an unpublished article as noindex' do
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}", params: { preview_token: draft_article.preview_token }
      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty

      get "/hc/#{portal.slug}/articles/#{article.slug}"
      expect(response.headers['X-Robots-Tag']).to be_nil
    end

    it 'skips the web widget on a preview of an unpublished article' do
      web_widget = create(:channel_widget, account: account)
      portal.update!(channel_web_widget: web_widget)
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}", params: { preview_token: draft_article.preview_token }
      expect(response.body).not_to include(web_widget.website_token)

      get "/hc/#{portal.slug}/articles/#{article.slug}"
      expect(response.body).to include(web_widget.website_token)
    end

    it 'hides the article actions menu on a preview of an unpublished article' do
      portal.update!(config: portal.config.merge('layout' => 'documentation'))
      draft_article = create(:article, category: category, status: :draft, portal: portal, author: agent)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}", params: { preview_token: draft_article.preview_token }
      expect(response.body).not_to include(I18n.t('public_portal.article_actions.view_markdown'))

      get "/hc/#{portal.slug}/articles/#{article.slug}"
      expect(response.body).to include(I18n.t('public_portal.article_actions.view_markdown'))
    end

    it 'returns the article with the id with a different locale' do
      article_in_locale = create(:article, category: category_2, portal: portal, account_id: account.id, author_id: agent.id)
      get "/hc/#{portal.slug}/articles/#{article_in_locale.slug}"
      expect(response).to have_http_status(:success)
    end

    it 'resolves the locale from the article itself for an uncategorized article' do
      uncategorized_article = create(:article, category: nil, locale: 'es', portal: portal,
                                               account_id: account.id, author_id: agent.id)
      get "/hc/#{portal.slug}/articles/#{uncategorized_article.slug}"
      expect(response).to have_http_status(:success)
      expect(response.body).to include('lang="es"')
    end

    it 'links to the matching published translation from the locale switcher' do
      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:success)
      expect(response.body).to include(%(value="/hc/#{portal.slug}/articles/#{translated_article.slug}"))
    end

    %i[draft archived].each do |status|
      it "falls back to the locale home for a #{status} translation" do
        translated_article.update!(status: status)

        get "/hc/#{portal.slug}/articles/#{article.slug}"

        expect(response).to have_http_status(:success)
        expect(response.body).to include(%(value="/hc/#{portal.slug}/es"))
        expect(response.body).not_to include("/hc/#{portal.slug}/articles/#{translated_article.slug}")
      end
    end

    it 'links to the original article and sibling translations from a translated article' do
      portal.update!(config: portal.config.merge('allowed_locales' => %w[en es fr]))
      french_article = create(:article, locale: 'fr', portal: portal, author: agent, associated_article_id: article.id)

      get "/hc/#{portal.slug}/articles/#{french_article.slug}"

      expect(response).to have_http_status(:success)
      expect(response.body).to include(
        %(value="/hc/#{portal.slug}/articles/#{article.slug}"),
        %(value="/hc/#{portal.slug}/articles/#{translated_article.slug}"),
        %(value="/hc/#{portal.slug}/articles/#{french_article.slug}")
      )
    end

    it 'returns not found for an article in another portal' do
      foreign_article = create(:article)

      get "/hc/#{portal.slug}/articles/#{foreign_article.slug}"

      expect(response).to have_http_status(:not_found)
    end

    it 'excludes translations from other portals' do
      portal.update!(config: portal.config.merge('allowed_locales' => %w[en es fr]))
      foreign_portal = create(:portal, config: { allowed_locales: ['fr'] })
      foreign_article = create(:article, portal: foreign_portal, locale: 'fr')
      foreign_article.update_column(:associated_article_id, article.id) # rubocop:disable Rails/SkipsModelValidations

      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:success)
      expect(response.body).to include(%(value="/hc/#{portal.slug}/fr"))
      expect(response.body).not_to include(foreign_article.slug)
    end

    it 'links to the matching article in the documentation layout' do
      portal.update!(config: portal.config.merge('layout' => 'documentation'))

      get "/hc/#{portal.slug}/articles/#{article.slug}"

      links = Nokogiri::HTML(response.body).css('header details a').map { |link| link['href'] }
      expect(links).to include("/hc/#{portal.slug}/articles/#{translated_article.slug}")
    end

    it 'uses the category locale after a translated category changes language' do
      portal.update!(config: portal.config.merge('allowed_locales' => %w[en es fr]))
      admin = create(:user, account: portal.account, role: :administrator)

      put "/api/v1/accounts/#{portal.account_id}/portals/#{portal.slug}/categories/#{category_2.id}",
          params: { category: { locale: 'fr' } }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:success)
      expect([category_2.reload.locale, translated_article.reload.locale]).to eq(%w[fr es])

      get "/hc/#{portal.slug}/articles/#{article.slug}"

      switchers = Nokogiri::HTML(response.body).css('select.locale-switcher')
      expect(switchers.size).to eq(2)
      switchers.each do |switcher|
        options = switcher.css('option').to_h { |option| [option.text, option['value']] }
        expect(options).to include('Spanish (es)' => "/hc/#{portal.slug}/es",
                                   'French (fr)' => "/hc/#{portal.slug}/articles/#{translated_article.slug}")
      end
    end
  end

  describe 'image URLs' do
    let(:blob) { get_blob_for(Rails.root.join('spec/assets/sample.png'), 'image/png') }
    let(:image_path) { Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true) }
    let(:content) { "![article image](http://localhost:3000#{image_path})" }
    let(:article_path) { "/hc/#{portal.slug}/articles/#{article.slug}" }

    around do |example|
      with_modified_env(FRONTEND_URL: 'http://localhost:3000', HELPCENTER_URL: 'http://help.example.test') { example.run }
    end

    before { article.update!(content: content) }

    it 'uses relative author avatars in classic article lists and documentation pages' do
      agent.avatar.attach(fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png'))
      { 'classic' => "/hc/#{portal.slug}/en/categories/#{category.slug}/articles", 'documentation' => article_path }.each do |layout, path|
        portal.update!(config: portal.config.merge('layout' => layout))
        get path

        expect(response).to have_http_status(:success)
        expect(Nokogiri::HTML5(response.body).css('img').map { |image| image['src'] }).to include(URI.parse(agent.avatar_url).request_uri)
      end
    end

    it 'keeps images relative across domain changes and removal without changing saved content' do
      [
        ['www.example.com', 'www.example.com', 'http://help.example.test'],
        ['docs.example.test', 'docs.example.test', 'http://help.example.test'],
        [nil, 'help.example.test', 'http://help.example.test'],
        [nil, 'localhost:3000', nil]
      ].each do |domain, host, help_center_url|
        portal.update!(custom_domain: domain)
        with_modified_env(HELPCENTER_URL: help_center_url) do
          host! host
          get article_path

          expect(response).to have_http_status(:success)
          expect(Nokogiri::HTML5(response.body).at_css('img[alt="article image"]')['src']).to eq(image_path)
        end
      end
      expect(article.reload.content).to eq(content)
    end

    it 'renders relative images in the plain dashboard preview' do
      get article_path, params: { show_plain_layout: true }

      expect(response).to have_http_status(:success)
      expect(Nokogiri::HTML5(response.body).at_css('img[alt="article image"]')['src']).to eq(image_path)
      expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
    end

    it 'serves the rendered signed image through the Help Center origin' do
      get article_path
      get Nokogiri::HTML5(response.body).at_css('img[alt="article image"]')['src']

      expect(response).to have_http_status(:redirect)
      expect(URI.parse(response.location).host).to eq(portal.custom_domain)
      follow_redirect!
      expect(response).to have_http_status(:success)
      expect(response.media_type).to eq('image/png')
      expect(response.body).to eq(blob.download)
    end

    it 'preserves saved content and absolute avatar URLs in exports' do
      agent.avatar.attach(fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png'))
      get "#{article_path}.json"

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['content']).to eq(content)
      expect(response.parsed_body.dig('author', 'thumbnail')).to eq(agent.avatar_url)
      get "#{article_path}.md"
      expect(response).to have_http_status(:success)
      expect(response.body).to eq(content)
    end
  end

  describe 'article links' do
    let(:article_path) { "/hc/#{portal.slug}/articles/#{article.slug}" }
    let(:link_rel) { Nokogiri::HTML5(response.body).at_css('a[href="https://partner.example.test/offer"]')['rel'] }

    before { article.update!(content: 'Read the [partner offer](https://partner.example.test/offer).') }

    context 'when on Chatwoot Cloud' do
      before do
        allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
        portal.account.enable_features!('help_center')
      end

      it 'marks links nofollow on portals without a custom domain' do
        portal.update!(custom_domain: nil)
        with_modified_env(HELPCENTER_URL: 'http://help.example.test') do
          host! 'help.example.test'
          get article_path
        end

        expect(response).to have_http_status(:success)
        expect(link_rel).to eq('nofollow ugc')
      end

      it 'keeps links to the app, help center and brand site followed on portals without a custom domain' do
        portal.update!(custom_domain: nil)
        GlobalConfig.clear_cache
        create(:installation_config, name: 'BRAND_URL', value: 'https://brand.example.test')
        links = %w[http://localhost:3000/app http://help.example.test/hc/other https://www.brand.example.test/pricing]
        article.update!(content: links.map { |url| "[link](#{url})" }.join(' '))
        with_modified_env(FRONTEND_URL: 'http://localhost:3000', HELPCENTER_URL: 'http://help.example.test') do
          host! 'help.example.test'
          get article_path
        end

        expect(response).to have_http_status(:success)
        rendered_links = Nokogiri::HTML5(response.body).css('a').select { |a| links.include?(a['href']) }
        expect(rendered_links.map { |a| a['rel'] }).to eq([nil, nil, nil])
      end

      it 'keeps links followed on portals with a custom domain' do
        get article_path

        expect(response).to have_http_status(:success)
        expect(link_rel).to be_nil
      end
    end

    context 'when self-hosted' do
      before { allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(false) }

      it 'keeps links followed on portals without a custom domain' do
        portal.update!(custom_domain: nil)
        with_modified_env(HELPCENTER_URL: 'http://help.example.test') do
          host! 'help.example.test'
          get article_path
        end

        expect(response).to have_http_status(:success)
        expect(link_rel).to be_nil
      end
    end
  end

  describe 'GET /public/api/v1/portals/:slug/articles/:slug.md (markdown)' do
    it 'serves the raw article markdown for a published article' do
      get "/hc/#{portal.slug}/articles/#{article.slug}.md"

      expect(response).to have_http_status(:success)
      expect(response.headers['Content-Type']).to include('text/markdown')
      expect(response.body).to eq(article.content)
    end

    it 'returns 404 for a draft article' do
      draft_article = create(:article, category: category, status: :draft, portal: portal, account_id: account.id, author_id: agent.id)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}.md"

      expect(response).to have_http_status(:not_found)
    end

    it 'returns 404 if the article does not exist' do
      get "/hc/#{portal.slug}/articles/non-existent-article.md"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /public/api/v1/portals/:slug/articles/:slug.png (tracking pixel)' do
    it 'serves a PNG image and increments view count for published article' do
      get "/hc/#{portal.slug}/articles/#{article.slug}.png"

      expect(response).to have_http_status(:success)
      expect(response.headers['Content-Type']).to eq('image/png')
      expect(response.headers['Cache-Control']).to include('max-age=86400')
      expect(response.headers['Cache-Control']).to include('private')
      expect(article.reload.views).to eq 1
    end

    it 'serves a PNG image but does not increment view count for draft article' do
      draft_article = create(:article, category: category, status: :draft, portal: portal, account_id: account.id, author_id: agent.id, views: 0)

      get "/hc/#{portal.slug}/articles/#{draft_article.slug}.png"

      expect(response).to have_http_status(:success)
      expect(response.headers['Content-Type']).to eq('image/png')
      expect(response.headers['Cache-Control']).to include('max-age=86400')
      expect(response.headers['Cache-Control']).to include('private')
      expect(draft_article.reload.views).to eq 0
    end

    it 'returns 404 if article does not exist' do
      get "/hc/#{portal.slug}/articles/non-existent-article.png"

      expect(response).to have_http_status(:not_found)
    end

    it 'sets proper cache headers for performance' do
      get "/hc/#{portal.slug}/articles/#{article.slug}.png"

      expect(response.headers['Cache-Control']).to include('max-age=86400')
      expect(response.headers['Cache-Control']).to include('private')
      expect(response.headers['Content-Type']).to eq('image/png')
    end
  end

  describe 'documentation layout sidebar for a region-variant locale' do
    let!(:th_portal) do
      create(:portal, slug: 'th-portal', custom_domain: 'th.example.com',
                      config: { allowed_locales: ['th_TH'], default_locale: 'th_TH', layout: 'documentation' })
    end
    let!(:th_category) do
      create(:category, name: 'TH Category', portal: th_portal, account_id: account.id, locale: 'th_TH', slug: 'th-cat')
    end
    let!(:th_article) do
      create(:article, category: th_category, portal: th_portal, account_id: account.id, author_id: agent.id, locale: 'th_TH')
    end

    before do
      create(:article, category: th_category, portal: th_portal, account_id: account.id, author_id: agent.id,
                       locale: 'th_TH', title: 'Sibling In Sidebar', status: :published)
    end

    it 'lists the category and sibling articles using the full portal locale' do
      host! 'th.example.com'
      get "/hc/#{th_portal.slug}/articles/#{th_article.slug}"

      expect(response).to have_http_status(:success)
      expect(response.body).to include('Sibling In Sidebar')
    end
  end

  describe 'search engine visibility' do
    it 'does not send a noindex header for a visible article' do
      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:success)
      expect(response.headers['X-Robots-Tag']).to be_nil
    end

    it 'sends a noindex header for an article hidden from search' do
      article.update!(meta: { 'noindex' => true })

      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response).to have_http_status(:success)
      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
    end

    it 'sends a noindex header for every article when the portal is hidden' do
      portal.update!(config: portal.config.merge('disable_search_indexing' => true))

      get "/hc/#{portal.slug}/articles/#{article.slug}"

      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(Nokogiri::HTML5(response.body).css('head link[rel="canonical"]')).to be_empty
    end
  end
end
