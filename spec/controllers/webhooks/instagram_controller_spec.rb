require 'rails_helper'

RSpec.describe 'Webhooks::InstagramController', type: :request do
  let(:client_secret) { 'test-instagram-secret' }

  def signature_for(body, secret = client_secret)
    "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, body)}"
  end

  def post_instagram_webhook(body, signature: signature_for(body), env: { INSTAGRAM_APP_SECRET: client_secret })
    with_modified_env env do
      post '/webhooks/instagram',
           params: body,
           headers: { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => signature }
    end
  end

  before do
    InstallationConfig.where(name: %w[FB_APP_SECRET IG_VERIFY_TOKEN INSTAGRAM_APP_SECRET INSTAGRAM_UNIFIED_APP_SECRET
                                      INSTAGRAM_VERIFY_TOKEN]).delete_all
    GlobalConfig.clear_cache
  end

  describe 'GET /webhooks/instagram' do
    def verify_with(params, env)
      with_modified_env env do
        get '/webhooks/instagram', params: { 'hub.challenge' => 'test-challenge', 'hub.mode' => 'subscribe' }.merge(params)
      end
    end

    it 'returns the challenge when the token matches IG_VERIFY_TOKEN' do
      verify_with({ 'hub.verify_token' => 'ig-token' }, { IG_VERIFY_TOKEN: 'ig-token' })

      expect(response).to have_http_status(:success)
      expect(response.body).to include 'test-challenge'
    end

    it 'returns the challenge when the token matches INSTAGRAM_VERIFY_TOKEN' do
      verify_with({ 'hub.verify_token' => 'instagram-token' }, { INSTAGRAM_VERIFY_TOKEN: 'instagram-token' })

      expect(response).to have_http_status(:success)
      expect(response.body).to include 'test-challenge'
    end

    it 'returns unauthorized when the token is wrong' do
      verify_with({ 'hub.verify_token' => 'invalid' }, { IG_VERIFY_TOKEN: 'ig-token' })

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns unauthorized when the token is missing and only one verify token is configured' do
      verify_with({}, { IG_VERIFY_TOKEN: 'ig-token' })

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns unauthorized when no verify token is configured' do
      verify_with({ 'hub.verify_token' => '' }, { IG_VERIFY_TOKEN: '', INSTAGRAM_VERIFY_TOKEN: '' })

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /webhooks/instagram' do
    let!(:dm_params) { build(:instagram_message_create_event).with_indifferent_access }
    let(:body) { dm_params.merge(object: 'instagram').to_json }

    it 'calls the instagram events job with the params for a valid signature' do
      allow(Webhooks::InstagramEventsJob).to receive(:perform_later)
      expect(Webhooks::InstagramEventsJob).to receive(:perform_later)

      post_instagram_webhook(body)
      expect(response).to have_http_status(:success)
    end

    it 'accepts webhook payloads signed with the Facebook app secret' do
      allow(Webhooks::InstagramEventsJob).to receive(:perform_later)
      expect(Webhooks::InstagramEventsJob).to receive(:perform_later)

      facebook_secret = 'test-facebook-secret'
      post_instagram_webhook(
        body,
        signature: signature_for(body, facebook_secret),
        env: { FB_APP_SECRET: facebook_secret }
      )

      expect(response).to have_http_status(:success)
    end

    it 'accepts the separate Unified Login Meta app secret' do
      allow(Webhooks::InstagramEventsJob).to receive(:perform_later)
      secret = 'unified-app-secret'
      post_instagram_webhook(body, signature: signature_for(body, secret), env: { INSTAGRAM_UNIFIED_APP_SECRET: secret })

      expect(response).to have_http_status(:success)
      expect(Webhooks::InstagramEventsJob).to have_received(:perform_later)
    end

    it 'enqueues the request body when the query string has conflicting fields' do
      allow(Webhooks::InstagramEventsJob).to receive(:perform_later)
      query = Rack::Utils.build_nested_query(object: 'instagram', entry: [{ id: 'query-entry', messaging: [{ message: { text: 'query' } }] }])

      with_modified_env INSTAGRAM_APP_SECRET: client_secret do
        post "/webhooks/instagram?#{query}",
             params: body,
             headers: { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => signature_for(body) }
      end

      expect(response).to have_http_status(:success)
      expect(Webhooks::InstagramEventsJob).to have_received(:perform_later).with(JSON.parse(body)['entry'])
    end

    it 'returns unauthorized when signature is missing' do
      allow(Webhooks::InstagramEventsJob).to receive(:perform_later)

      with_modified_env INSTAGRAM_APP_SECRET: client_secret do
        post '/webhooks/instagram',
             params: body,
             headers: { 'CONTENT_TYPE' => 'application/json' }
      end

      expect(response).to have_http_status(:unauthorized)
      expect(Webhooks::InstagramEventsJob).not_to have_received(:perform_later)
    end

    it 'returns unauthorized when signature is invalid' do
      allow(Webhooks::InstagramEventsJob).to receive(:perform_later)

      post_instagram_webhook(body, signature: 'sha256=invalid-signature')

      expect(response).to have_http_status(:unauthorized)
      expect(Webhooks::InstagramEventsJob).not_to have_received(:perform_later)
    end

    context 'when receiving a comment notification' do
      let(:comment_value) do
        { id: 'comment-1', text: 'Hello', from: { id: 'ig-user-1', username: 'customer' }, media: { id: 'media-1' } }
      end

      [
        ['changes', ->(value) { { id: 'business-1', time: 1, changes: [{ field: 'comments', value: value }] } }],
        ['entry-level field/value', ->(value) { { id: 'business-1', time: 1, field: 'comments', value: value } }]
      ].each do |shape, entry_builder|
        it "verifies the signature and enqueues a #{shape} payload" do
          allow(Webhooks::InstagramEventsJob).to receive(:perform_later)
          comment_body = { object: 'instagram', entry: [entry_builder.call(comment_value)] }.to_json

          post_instagram_webhook(comment_body)

          expect(response).to have_http_status(:success)
          expect(Webhooks::InstagramEventsJob).to have_received(:perform_later).once
        end
      end

      it 'rejects an unsigned comment notification' do
        allow(Webhooks::InstagramEventsJob).to receive(:perform_later)
        comment_body = { object: 'instagram', entry: [{ id: 'business-1', changes: [{ field: 'comments', value: comment_value }] }] }.to_json

        post_instagram_webhook(comment_body, signature: 'sha256=invalid')

        expect(response).to have_http_status(:unauthorized)
        expect(Webhooks::InstagramEventsJob).not_to have_received(:perform_later)
      end
    end

    context 'when processing echo events' do
      let!(:echo_params) { build(:instagram_story_mention_event_with_echo).with_indifferent_access }
      let(:echo_body) { echo_params.merge(object: 'instagram').to_json }

      it 'delays processing for echo events by 2 seconds' do
        job_double = class_double(Webhooks::InstagramEventsJob)
        allow(Webhooks::InstagramEventsJob).to receive(:set).with(wait: 2.seconds).and_return(job_double)
        allow(job_double).to receive(:perform_later)

        post_instagram_webhook(echo_body)
        expect(response).to have_http_status(:success)
        expect(Webhooks::InstagramEventsJob).to have_received(:set).with(wait: 2.seconds)
        expect(job_double).to have_received(:perform_later)
      end
    end
  end
end
