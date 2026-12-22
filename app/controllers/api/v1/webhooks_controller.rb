class Api::V1::WebhooksController < ApplicationController
  skip_before_action :authenticate_user!, raise: false
  skip_before_action :set_current_user
  before_action :verify_twitter_signature!, only: :twitter_events

  def twitter_crc
    render json: { response_token: "sha256=#{twitter_client.generate_crc(params[:crc_token])}" }
  end

  def twitter_events
    twitter_consumer.consume
    head :ok
  rescue StandardError => e
    ChatwootExceptionTracker.new(e).capture_exception
    head :ok
  end

  private

  # Twitter signs each webhook delivery over the raw request body with the app's
  # consumer secret: `X-Twitter-Webhooks-Signature: sha256=<base64 hmac-sha256>`.
  # Without this, `for_user_id` alone (a public Twitter numeric id) selects which
  # connected inbox a caller's direct_message_events/tweet_create_events land in.
  def verify_twitter_signature!
    secret = ENV.fetch('TWITTER_CONSUMER_SECRET', nil)
    return head :unauthorized if secret.blank?

    signature_header = request.headers['X-Twitter-Webhooks-Signature']
    return head :unauthorized if signature_header.blank?

    body = request.body.read
    request.body.rewind
    expected = "sha256=#{Base64.strict_encode64(OpenSSL::HMAC.digest('sha256', secret, body))}"

    head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(expected, signature_header)
  end

  def twitter_client
    Twitty::Facade.new do |config|
      config.consumer_secret = ENV.fetch('TWITTER_CONSUMER_SECRET', nil)
    end
  end

  def twitter_consumer
    @twitter_consumer ||= ::Webhooks::Twitter.new(params)
  end
end
