require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Portals', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_1) { create(:user, account: account, role: :agent) }
  let(:agent_2) { create(:user, account: account, role: :agent) }
  let!(:portal) { create(:portal, slug: 'portal-1', name: 'test_portal', account_id: account.id) }

  describe 'GET /api/v1/accounts/{account.id}/portals' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/portals"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'get all portals' do
        portal2 = create(:portal, name: 'test_portal_2', account_id: account.id, slug: 'portal-2')
        expect(portal2.id).not_to be_nil
        get "/api/v1/accounts/#{account.id}/portals",
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].length).to be 2
        expect(json_response['payload'][0]['id']).to be portal.id
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/portals/{portal.slug}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/portals"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'get one portals' do
        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eq portal.name
        expect(json_response['meta']['all_articles_count']).to eq 0
      end

      it 'returns portal articles metadata' do
        portal.update(config: { allowed_locales: %w[en es], default_locale: 'en' })
        en_cat = create(:category, locale: :en, portal_id: portal.id, slug: 'en-cat')
        es_cat = create(:category, locale: :es, portal_id: portal.id, slug: 'es-cat')
        create(:article, category_id: en_cat.id, portal_id: portal.id, author_id: agent.id)
        create(:article, category_id: en_cat.id, portal_id: portal.id, author_id: admin.id)
        create(:article, category_id: es_cat.id, portal_id: portal.id, author_id: agent.id)

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}?locale=en",
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eq portal.name
        expect(json_response['meta']['all_articles_count']).to eq 2
        expect(json_response['meta']['mine_articles_count']).to eq 1
      end

      it 'returns not found for a slug that does not exist' do
        get "/api/v1/accounts/#{account.id}/portals/nonexistent-slug",
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body['error']).to eq 'Resource could not be found'
      end

      it 'returns not found for a slug that belongs to another account' do
        other_portal = create(:portal)

        get "/api/v1/accounts/#{account.id}/portals/#{other_portal.slug}",
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/portals' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/portals",
             params: {},
             headers: agent.create_new_auth_token

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'creates portal' do
        portal_params = {
          portal: {
            name: 'test_portal',
            slug: 'test_kbase',
            custom_domain: 'https://support.chatwoot.dev'
          }
        }
        post "/api/v1/accounts/#{account.id}/portals",
             params: portal_params,
             headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eql('test_portal')
        expect(json_response['custom_domain']).to eql('support.chatwoot.dev')
      end

      it 'creates portal with the documentation layout by default' do
        post "/api/v1/accounts/#{account.id}/portals",
             params: { portal: { name: 'test_portal', slug: 'test_kbase' } },
             headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body.dig('config', 'layout')).to eq('documentation')
        expect(Portal.find_by(slug: 'test_kbase').config['layout']).to eq('documentation')
      end

      it 'creates portal when custom_domain is omitted from request body' do
        portal_params = {
          portal: {
            name: 'test_portal_no_domain',
            slug: 'test_kbase_no_domain'
          }
        }
        post "/api/v1/accounts/#{account.id}/portals",
             params: portal_params,
             headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eql('test_portal_no_domain')
        expect(json_response['custom_domain']).to be_nil
      end

      it 'creates portal when custom_domain is blank' do
        portal_params = {
          portal: {
            name: 'test_portal_blank_domain',
            slug: 'test_kbase_blank_domain',
            custom_domain: ''
          }
        }
        post "/api/v1/accounts/#{account.id}/portals",
             params: portal_params,
             headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eql('test_portal_blank_domain')
        expect(json_response['custom_domain']).to be_blank
      end
    end
  end

  describe 'PUT /api/v1/accounts/{account.id}/portals/{portal.slug}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}", params: {}

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'updates portal' do
        portal_params = {
          portal: {
            name: 'updated_test_portal',
            config: { 'allowed_locales' => %w[en es], 'draft_locales' => ['es'], 'default_locale' => 'en' }
          }
        }

        expect(portal.name).to eql('test_portal')

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: portal_params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['name']).to eql(portal_params[:portal][:name])
        expect(json_response['config']).to eql(
          {
            'allowed_locales' => [
              { 'articles_count' => 0, 'categories_count' => 0, 'code' => 'en', 'draft' => false },
              { 'articles_count' => 0, 'categories_count' => 0, 'code' => 'es', 'draft' => true }
            ],
            'default_locale' => 'en',
            'layout' => 'documentation',
            'visibility' => 'public',
            'social_profiles' => {},
            'footer_text' => nil,
            'footer_columns' => [],
            'locale_translations' => {},
            'popular_content' => {},
            'analytics' => {},
            'disable_search_indexing' => false
          }
        )
      end

      it 'allows administrators to set analytics config' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { config: { analytics: { ga4_measurement_id: 'G-ADMIN12345' } } } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(portal.reload.config['analytics']).to eq('ga4_measurement_id' => 'G-ADMIN12345')
      end

      it 'updates the footer text and link columns' do
        footer_columns = [{ name: 'Legal', links: [{ label: 'Imprint', url: 'https://example.com/imprint' }] }]

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { config: { footer_text: '© Acme GmbH', footer_columns: footer_columns } } },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['config']).to include(
          'footer_text' => '© Acme GmbH',
          'footer_columns' => [{ 'name' => 'Legal', 'links' => [{ 'label' => 'Imprint', 'url' => 'https://example.com/imprint' }] }]
        )
      end

      it 'removes the footer columns when an empty list is sent' do
        portal.update!(config: { footer_columns: [{ name: 'Legal', links: [{ label: 'Imprint', url: 'https://example.com/imprint' }] }] })

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { config: { footer_columns: [] } } },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(portal.reload.config['footer_columns']).to eq([])
      end

      it 'rejects footer columns that are not a list' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { config: { footer_columns: { name: 'Legal', links: { label: 'Imprint' } } } } },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'allows administrators to password protect the portal' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { password: 'opensesame1', config: { visibility: 'private_with_password' } } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['config']['visibility']).to eq('private_with_password')
        expect(response.body).not_to include('password_digest')
        expect(portal.reload.authenticate('opensesame1')).to eq(portal)
      end

      it 'rejects password protection without a password' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { config: { visibility: 'private_with_password' } } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:unprocessable_entity)
        expect(portal.reload.visibility).to eq('public')
      end

      it 'rejects an unsupported visibility' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { config: { visibility: 'secret' } } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'preserves drafted locales when draft_locales is omitted' do
        portal.update!(config: { allowed_locales: %w[en es fr], draft_locales: ['es'], default_locale: 'en' })

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: {
              portal: {
                config: { allowed_locales: %w[en es fr], default_locale: 'en' }
              }
            },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        portal.reload
        expect(portal.draft_locale_codes).to eq(['es'])
        expect(response.parsed_body.dig('config', 'allowed_locales')).to include(
          a_hash_including('code' => 'es', 'draft' => true)
        )
      end

      it 'archive portal' do
        portal_params = {
          portal: {
            archived: true
          }
        }

        expect(portal.archived).to be_falsy

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: portal_params,
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['archived']).to eql(portal_params[:portal][:archived])

        portal.reload
        expect(portal.archived).to be_truthy
      end

      it 'does not raise when blob_id is an integer (existing logo re-sent by frontend)' do
        portal.logo.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { name: 'updated_name' }, blob_id: portal.logo.blob.id },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['name']).to eq('updated_name')
        expect(portal.reload.logo).to be_attached
      end

      it 'attaches the dark mode logo from dark_logo_blob_id' do
        blob = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png',
                                                      content_type: 'image/png')

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { name: portal.name }, dark_logo_blob_id: blob.signed_id },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['dark_logo']['blob_id']).to eq(blob.signed_id)
        expect(portal.reload.logo).not_to be_attached
      end

      it 'ignores a logo blob attached in another account' do
        other_portal = create(:portal, account: create(:account))
        other_portal.logo.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: { portal: { name: portal.name }, blob_id: other_portal.logo.blob.signed_id },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(portal.reload.logo).not_to be_attached
      end

      it 'does not allow associating an inbox from another account' do
        other_account = create(:account)
        foreign_inbox = create(:inbox, account: other_account)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: {
              portal: { name: portal.name },
              inbox_id: foreign_inbox.id
            },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:not_found)
        expect(portal.reload.channel_web_widget_id).to be_nil
      end

      it 'clears associated web widget when inbox selection is blank' do
        web_widget_inbox = create(:inbox, account: account)
        portal.update!(channel_web_widget: web_widget_inbox.channel)

        expect(portal.channel_web_widget_id).to eq(web_widget_inbox.channel.id)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
            params: {
              portal: { name: portal.name },
              inbox_id: ''
            },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        portal.reload
        expect(portal.channel_web_widget_id).to be_nil
        expect(response.parsed_body['inbox']).to be_nil
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/portals/{portal.slug}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'deletes portal' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}",
               headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        deleted_portal = Portal.find_by(id: portal.slug)
        expect(deleted_portal).to be_nil
      end
    end
  end

  # Portal members endpoint removed

  describe 'DELETE /api/v1/accounts/{account.id}/portals/{portal.slug}/logo' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/logo"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      before do
        portal.logo.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      end

      it 'throw error if agent' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/logo",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'delete portal logo if admin' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/logo",
               headers: admin.create_new_auth_token,
               as: :json

        expect { portal.logo.attachment.reload }.to raise_error(ActiveRecord::RecordNotFound)
        expect(response).to have_http_status(:success)
      end

      it 'deletes only the dark mode logo when dark is true' do
        portal.dark_logo.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')

        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/logo",
               params: { dark: true },
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(portal.reload.dark_logo).not_to be_attached
        expect(portal.logo).to be_attached
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/portals/{portal.slug}/remove_locale' do
    let!(:portal) { create(:portal, slug: 'portal-locales', account_id: account.id, config: { allowed_locales: %w[en es], default_locale: 'en' }) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/remove_locale", params: { locale: 'es' }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'throws error if agent' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/remove_locale",
               params: { locale: 'es' },
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it 'removes the locale with its articles and categories' do
        es_category = create(:category, portal: portal, locale: 'es', slug: 'es-category')
        es_article = create(:article, portal: portal, account: account, category: es_category, locale: 'es')
        es_uncategorized_article = create(:article, portal: portal, account: account, locale: 'es')
        en_article = create(:article, portal: portal, account: account, locale: 'en')

        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/remove_locale",
               params: { locale: 'es' },
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['config']['allowed_locales'].pluck('code')).to eq(%w[en])
        expect(portal.reload.allowed_locale_codes).to eq(%w[en])
        expect(Article.where(id: [es_article.id, es_uncategorized_article.id])).to be_empty
        expect(Category.where(id: es_category.id)).to be_empty
        expect(portal.articles).to contain_exactly(en_article)
      end

      it 'removes the translations and popular content saved for the locale' do
        portal.update!(config: {
                         locale_translations: { en: { name: 'Help Center' }, es: { name: 'Centro de ayuda' } },
                         popular_content: { en: { article_ids: [1] }, es: { article_ids: [2] } }
                       })

        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/remove_locale",
               params: { locale: 'es' },
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(portal.reload.config['locale_translations']).to eq({ 'en' => { 'name' => 'Help Center' } })
        expect(portal.config['popular_content']).to eq({ 'en' => { 'article_ids' => [1] } })
      end

      it 'does not remove the default locale' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/remove_locale",
               params: { locale: 'en' },
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(portal.reload.allowed_locale_codes).to eq(%w[en es])
      end

      it 'rejects a list of locales' do
        en_article = create(:article, portal: portal, account: account, locale: 'en')
        es_article = create(:article, portal: portal, account: account, locale: 'es')

        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/remove_locale",
               params: { locale: %w[en es] },
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(portal.articles).to contain_exactly(en_article, es_article)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/portals/{portal.slug}/send_instructions' do
    let(:portal_with_domain) { create(:portal, slug: 'portal-with-domain', account_id: account.id, custom_domain: 'docs.example.com') }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal_with_domain.slug}/send_instructions",
             params: { email: 'dev@example.com' }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated agent' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal_with_domain.slug}/send_instructions",
             headers: agent.create_new_auth_token,
             params: { email: 'dev@example.com' },
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated admin' do
      it 'returns error when email is missing' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal_with_domain.slug}/send_instructions",
             headers: admin.create_new_auth_token,
             params: {},
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('Email is required')
      end

      it 'returns error when email is invalid' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal_with_domain.slug}/send_instructions",
             headers: admin.create_new_auth_token,
             params: { email: 'invalid-email' },
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('Invalid email format')
      end

      it 'returns error when custom domain is not configured' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/send_instructions",
             headers: admin.create_new_auth_token,
             params: { email: 'dev@example.com' },
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('Custom domain is not configured')
      end

      it 'sends instructions successfully' do
        mailer_double = instance_double(ActionMailer::MessageDelivery)
        allow(PortalInstructionsMailer).to receive(:send_cname_instructions).and_return(mailer_double)
        allow(mailer_double).to receive(:deliver_later)

        post "/api/v1/accounts/#{account.id}/portals/#{portal_with_domain.slug}/send_instructions",
             headers: admin.create_new_auth_token,
             params: { email: 'dev@example.com' },
             as: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['message']).to eq('Instructions sent successfully')
        expect(PortalInstructionsMailer).to have_received(:send_cname_instructions)
          .with(portal: portal_with_domain, recipient_email: 'dev@example.com')
      end
    end
  end

  describe 'config.disable_search_indexing' do
    let(:portal_url) { "/api/v1/accounts/#{account.id}/portals/#{portal.slug}" }

    it 'hides the portal from search engines' do
      put portal_url, params: { portal: { config: { disable_search_indexing: true } } },
                      headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body.dig('config', 'disable_search_indexing')).to be(true)
      expect(portal.reload.search_indexing_disabled?).to be(true)
    end

    it 'rejects a non-boolean value' do
      put portal_url, params: { portal: { config: { disable_search_indexing: 'true' } } },
                      headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(portal.reload.search_indexing_disabled?).to be(false)
    end
  end
end
