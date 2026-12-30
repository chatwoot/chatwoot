require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Articles', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let!(:portal) { create(:portal, name: 'test_portal', account_id: account.id, config: { allowed_locales: %w[en es fr] }) }
  let!(:category) { create(:category, name: 'category', portal: portal, account_id: account.id, locale: 'en', slug: 'category_slug') }
  let(:spanish_category) { create(:category, portal: portal, locale: 'es') }
  let(:french_category) { create(:category, portal: portal, locale: 'fr') }
  let!(:article) { create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id) }

  describe 'GET /api/v1/accounts/{account.id}/portals/{portal.slug}/articles/{article.id}/preview_token' do
    let(:draft_article) { create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id, status: :draft) }

    it 'returns a preview token for the article' do
      get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{draft_article.id}/preview_token",
          headers: admin.create_new_auth_token

      expect(response).to have_http_status(:success)
      expect(Article.find_signed(response.parsed_body['preview_token'], purpose: :preview)).to eq(draft_article)
    end

    it 'returns unauthorized for an agent without help center access' do
      get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{draft_article.id}/preview_token",
          headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/portals/{portal.slug}/articles' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'creates article' do
        article_params = {
          article: {
            category_id: category.id,
            description: 'test description',
            title: 'MyTitle',
            slug: 'my-title',
            content: 'This is my content.',
            status: :published,
            author_id: agent.id,
            position: 3
          }
        }
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
             params: article_params,
             headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload']['title']).to eql('MyTitle')
        expect(json_response['payload']['status']).to eql('published')
        expect(json_response['payload']['position']).to be(3)
      end

      it 'rejects a cross-account author without exposing their details' do
        foreign_user = create(:user, account: create(:account), role: :agent)
        article_params = {
          article: {
            category_id: category.id,
            title: 'MyTitle',
            slug: 'my-title',
            content: 'This is my content.',
            status: :published,
            author_id: foreign_user.id
          }
        }
        expect do
          post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
               params: article_params,
               headers: admin.create_new_auth_token
        end.not_to(change { portal.articles.count })

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body).to eq('error' => 'Invalid author ID')
        expect(response.body).not_to include(foreign_user.email)
      end

      it 'rejects a malformed author_id without raising' do
        [%w[3 4], ' 3 ', '3abc'].each do |bad_author_id|
          post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
               params: { article: { title: 'MyTitle', slug: 'my-title', content: 'This is my content.', author_id: bad_author_id } },
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body).to eq('error' => 'Invalid author ID')
        end
      end

      it 'rejects a category from another account' do
        foreign_category = create(:category, slug: 'foreign', locale: 'en', portal: create(:portal, account: create(:account)))

        expect do
          post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
               params: { article: { category_id: foreign_category.id, title: 'MyTitle', content: 'My content', status: :published,
                                    author_id: agent.id } },
               headers: admin.create_new_auth_token
        end.not_to(change(Article, :count))

        expect(response).to have_http_status(:unprocessable_entity)
        expect(foreign_category.articles).to be_empty
      end

      it 'rejects a translation link to an article from another account' do
        foreign_article = create(:article, portal: create(:portal, account: create(:account)))

        expect do
          post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
               params: { article: { title: 'MyTitle', content: 'My content', author_id: agent.id, associated_article_id: foreign_article.id } },
               headers: admin.create_new_auth_token
        end.not_to(change(Article, :count))

        expect(response).to have_http_status(:not_found)
      end

      it 'creates article even if category is not provided' do
        article_params = {
          article: {
            category_id: nil,
            description: 'test description',
            title: 'MyTitle',
            slug: 'my-title',
            content: 'This is my content.',
            status: :published,
            author_id: agent.id,
            position: 3
          }
        }
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
             params: article_params,
             headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload']['title']).to eql('MyTitle')
        expect(json_response['payload']['status']).to eql('published')
        expect(json_response['payload']['position']).to be(3)
      end

      it 'creates article as draft when status is not provided' do
        article_params = {
          article: {
            category_id: category.id,
            description: 'test description',
            title: 'DraftTitle',
            slug: 'draft-title',
            content: 'This is my draft content.',
            author_id: agent.id
          }
        }
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
             params: article_params,
             headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload']['title']).to eql('DraftTitle')
        expect(json_response['payload']['status']).to eql('draft')
      end

      it 'associate to the root article' do
        root_article = create(:article, category: category, slug: 'root-article', portal: portal, account_id: account.id, author_id: agent.id,
                                        associated_article_id: nil)
        parent_article = create(:article, category: spanish_category, slug: 'parent-article', portal: portal, account_id: account.id,
                                          author_id: agent.id, associated_article_id: root_article.id)

        article_params = {
          article: {
            category_id: french_category.id,
            description: 'test description',
            title: 'MyTitle',
            slug: 'MyTitle',
            content: 'This is my content.',
            status: :published,
            author_id: agent.id,
            associated_article_id: parent_article.id
          }
        }
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
             params: article_params,
             headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload']['title']).to eql('MyTitle')

        category = Article.find(json_response['payload']['id'])
        expect(category.associated_article_id).to eql(root_article.id)
      end

      it 'associate to the current parent article' do
        parent_article = create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id, associated_article_id: nil)

        article_params = {
          article: {
            category_id: spanish_category.id,
            description: 'test description',
            title: 'MyTitle',
            slug: 'MyTitle',
            content: 'This is my content.',
            status: :published,
            author_id: agent.id,
            associated_article_id: parent_article.id
          }
        }
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
             params: article_params,
             headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload']['title']).to eql('MyTitle')

        category = Article.find(json_response['payload']['id'])
        expect(category.associated_article_id).to eql(parent_article.id)
      end
    end
  end

  describe 'PUT /api/v1/accounts/{account.id}/portals/{portal.slug}/articles/{article.id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'updates article' do
        article_params = {
          article: {
            title: 'MyTitle2',
            status: 'published',
            description: 'test_description',
            position: 5
          }
        }

        expect(article.title).not_to eql(article_params[:article][:title])

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: article_params,
            headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload']['title']).to eql(article_params[:article][:title])
        expect(json_response['payload']['status']).to eql(article_params[:article][:status])
        expect(json_response['payload']['position']).to eql(article_params[:article][:position])
      end

      it 'normalizes a selected translation to its root article' do
        root_article = create(:article, category: french_category, portal: portal, account_id: account.id, author_id: agent.id)
        translation = create(:article, category: spanish_category, portal: portal, account_id: account.id, author_id: agent.id,
                                       associated_article_id: root_article.id)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: { article: { associated_article_id: translation.id } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(article.reload.associated_article_id).to eq(root_article.id)
        expect(response.parsed_body['payload']).to include(
          'associated_article_id' => root_article.id,
          'root_article' => include('id' => root_article.id)
        )
      end

      it 'returns a null root article when an article is unlinked' do
        root_article = create(:article, category: spanish_category, portal: portal, account_id: account.id, author_id: agent.id)
        article.update!(associated_article_id: root_article.id)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: { article: { associated_article_id: nil } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(article.reload.associated_article_id).to be_nil
        expect(response.parsed_body['payload']).to include(
          'associated_article_id' => nil,
          'root_article' => nil
        )
      end

      it 'keeps a root article unlinked when one of its translations is selected' do
        translation = create(:article, category: spanish_category, portal: portal, account_id: account.id, author_id: agent.id,
                                       associated_article_id: article.id)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: { article: { associated_article_id: translation.id } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(article.reload.associated_article_id).to be_nil
        expect(response.parsed_body['payload']).to include(
          'associated_article_id' => nil,
          'root_article' => nil
        )
      end

      it 'rejects moving an article to a category from another portal' do
        other_category = create(:category, slug: 'other', locale: 'en', portal: create(:portal, account: account))

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: { article: { category_id: other_category.id } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:unprocessable_entity)
        expect(article.reload.category_id).to eq(category.id)
      end

      it 'ignores a cross-account author while updating other attributes' do
        foreign_user = create(:user, account: create(:account), role: :agent)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: { article: { title: 'Updated title', author_id: foreign_user.id } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body.dig('payload', 'title')).to eq('Updated title')
        expect(response.parsed_body.dig('payload', 'author', 'id')).to eq(agent.id)
        expect(response.body).not_to include(foreign_user.email)
        expect(article.reload.author_id).to eq(agent.id)
      end

      it 'allows editing an article whose author is no longer an account member' do
        foreign_user = create(:user, account: create(:account), role: :agent)
        article.update!(author_id: foreign_user.id)

        put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            params: { article: { title: 'Updated title', author_id: foreign_user.id } },
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(article.reload.title).to eq('Updated title')
      end

      it 'stages a 50,000-character draft without bumping updated_at' do
        draft_content = 'a' * 50_000
        expect do
          put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
              params: { article: { draft_title: 'Draft title', draft_content: draft_content } },
              headers: admin.create_new_auth_token
        end.not_to(change { article.reload.updated_at })

        expect(response).to have_http_status(:success)
        expect(article.draft_title).to eq('Draft title')
        expect(article.draft_content).to eq(draft_content)
      end

      it 'rejects an over-length draft without persisting it' do
        expect do
          put "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
              params: { article: { draft_content: 'a' * 50_001 } },
              headers: admin.create_new_auth_token
        end.not_to(change { article.reload.draft_content })

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to include('too long')
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/portals/{portal.slug}/articles/{article.id}' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}", params: {}
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'deletes category' do
        delete "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
               headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        deleted_article = Article.find_by(id: article.id)
        expect(deleted_article).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/portals/{portal.slug}/articles/reorder' do
    let!(:article_2) do
      create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id, position: 20)
    end
    let(:positions_hash) do
      {
        article.id => 20,
        article_2.id => 10
      }
    end

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/reorder",
             params: { positions_hash: positions_hash }
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'reorders articles' do
        post "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/reorder",
             params: { positions_hash: positions_hash },
             headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(article.reload.position).to eq(20)
        expect(article_2.reload.position).to eq(10)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/portals/{portal.slug}/articles' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'get all articles' do
        article2 = create(:article, account_id: account.id, portal: portal, category: category, author_id: agent.id)
        expect(article2.id).not_to be_nil

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
            headers: admin.create_new_auth_token,
            params: {}
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].count).to be 2
      end

      it 'get all articles with uncategorized articles' do
        article2 = create(:article, account_id: account.id, portal: portal, category: nil, locale: 'en', author_id: agent.id)
        expect(article2.id).not_to be_nil

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
            headers: admin.create_new_auth_token,
            params: {}
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].count).to be 2
        expect(json_response['payload'][0]['id']).to eq article2.id
        expect(json_response['payload'][0]['category']['id']).to be_nil
      end

      it 'get all articles with searched params' do
        article2 = create(:article, account_id: account.id, portal: portal, category: category, author_id: agent.id)
        expect(article2.id).not_to be_nil

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
            headers: admin.create_new_auth_token,
            params: { category_slug: category.slug }
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].count).to be 2
      end

      it 'get all articles with searched text query' do
        article2 = create(:article,
                          account_id: account.id,
                          portal: portal,
                          category: category,
                          author_id: agent.id,
                          content: 'this is some test and funny content')
        expect(article2.id).not_to be_nil

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles",
            headers: admin.create_new_auth_token,
            params: { query: 'funny' }
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['payload'].count).to be 1
        expect(json_response['meta']['all_articles_count']).to be 2
        expect(json_response['meta']['articles_count']).to be 1
        expect(json_response['meta']['mine_articles_count']).to be 0
      end
    end

    describe 'GET /api/v1/accounts/{account.id}/portals/{portal.slug}/articles/{article.id}' do
      it 'get article' do
        article2 = create(:article, account_id: account.id, portal: portal, category: category, author_id: agent.id)
        expect(article2.id).not_to be_nil

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article2.id}",
            headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        expect(json_response['payload']['title']).to eq(article2.title)
        expect(json_response['payload']['id']).to eq(article2.id)
      end

      it 'does not expose an author who is not a member of the account' do
        foreign_user = create(:user, account: create(:account), role: :agent)
        article.update!(author_id: foreign_user.id)

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}",
            headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['payload']).not_to have_key('author')
        expect(response.body).not_to include(foreign_user.email)
      end

      it 'get associated articles' do
        root_article = create(:article, category: category, portal: portal, account_id: account.id, author_id: agent.id, associated_article_id: nil)
        child_article_1 = create(:article, slug: 'child-1', category: spanish_category, portal: portal, account_id: account.id, author_id: agent.id,
                                           associated_article_id: root_article.id)
        child_article_2 = create(:article, slug: 'child-2', category: french_category, portal: portal, account_id: account.id, author_id: agent.id,
                                           associated_article_id: root_article.id)

        get "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{root_article.id}",
            headers: admin.create_new_auth_token
        expect(response).to have_http_status(:success)
        json_response = response.parsed_body

        expect(json_response['payload']['associated_articles'].length).to eq(2)
        associated_articles_ids = json_response['payload']['associated_articles'].pluck('id')
        expect(associated_articles_ids).to contain_exactly(child_article_1.id, child_article_2.id)
        expect(json_response['payload']['id']).to eq(root_article.id)
      end
    end
  end

  describe 'meta.noindex' do
    let(:article_url) { "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles/#{article.id}" }

    it 'hides the article from search engines' do
      put article_url, params: { article: { meta: { noindex: true } } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(article.reload.noindex?).to be(true)
    end

    it 'rejects a non-boolean value' do
      put article_url, params: { article: { meta: { noindex: 'true' } } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(article.reload.meta['noindex']).to be_nil
    end
  end

  describe 'requests sent to the custom domain of a portal in another account' do
    let(:other_account) { create(:account) }
    let(:other_admin) { create(:user, account: other_account, role: :administrator) }
    let!(:other_portal) { create(:portal, account_id: other_account.id, custom_domain: 'help.other-account.test') }
    let!(:other_category) { create(:category, portal: other_portal, account_id: other_account.id, locale: 'en', slug: 'other-category') }
    let!(:other_article) do
      create(:article, category: other_category, portal: other_portal, account_id: other_account.id, author_id: other_admin.id, status: :draft)
    end
    let(:articles_url) { "/api/v1/accounts/#{account.id}/portals/#{portal.slug}/articles" }

    context 'when the host is the other portal custom domain' do
      before { host! other_portal.custom_domain }

      it 'lists only the articles of the portal in the account' do
        get articles_url, headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(article.id)
      end

      it 'does not return an article of the other portal' do
        get "#{articles_url}/#{other_article.id}", headers: admin.create_new_auth_token

        expect(response).to have_http_status(:not_found)
      end

      it 'creates the article in the portal of the account' do
        post articles_url,
             params: { article: { title: 'New article', content: 'Content', category_id: category.id, author_id: admin.id } },
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(other_portal.articles.count).to eq(1)
        expect(Article.find(response.parsed_body['payload']['id']).portal_id).to eq(portal.id)
      end

      it 'does not update an article of the other portal' do
        put "#{articles_url}/#{other_article.id}",
            params: { article: { title: 'Changed' } },
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:not_found)
        expect(other_article.reload.title).not_to eq('Changed')
      end

      it 'does not delete an article of the other portal' do
        delete "#{articles_url}/#{other_article.id}", headers: admin.create_new_auth_token

        expect(response).to have_http_status(:not_found)
        expect(Article.exists?(other_article.id)).to be(true)
      end
    end

    context 'when the forwarded host is the other portal custom domain' do
      it 'does not return an article of the other portal' do
        get "#{articles_url}/#{other_article.id}",
            headers: admin.create_new_auth_token.merge('X-Forwarded-Host' => other_portal.custom_domain)

        expect(response).to have_http_status(:not_found)
      end
    end

    context 'when the host is the custom domain of the portal in the account' do
      before do
        portal.update!(custom_domain: 'help.account.test')
        host! portal.custom_domain
      end

      it 'returns the article' do
        get "#{articles_url}/#{article.id}", headers: admin.create_new_auth_token

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['payload']['id']).to eq(article.id)
      end
    end
  end
end
