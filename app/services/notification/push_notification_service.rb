class Notification::PushNotificationService
  include Rails.application.routes.url_helpers

  pattr_initialize [:notification!]

  def perform
    return unless user_subscribed_to_notification?

    notification_subscriptions.each do |subscription|
      send_browser_push(subscription)
      send_fcm_push(subscription)
      send_push_via_chatwoot_hub(subscription)
    end
  end

  private

  delegate :user, to: :notification
  delegate :notification_subscriptions, to: :user
  delegate :notification_settings, to: :user

  def user_subscribed_to_notification?
    notification_setting = notification_settings.find_by(account_id: notification.account.id)
    return true if notification_setting.public_send("push_#{notification.notification_type}?")

    false
  end

  def conversation
    @conversation ||= notification.conversation
  end

  def push_message
    {
      title: notification.push_message_title,
      tag: "#{notification.notification_type}_#{conversation.display_id}_#{notification.id}",
      url: push_url
    }
  end

  def push_url
    app_account_conversation_url(account_id: conversation.account_id, id: conversation.display_id)
  end

  def can_send_browser_push?(subscription)
    VapidService.public_key && subscription.browser_push?
  end

  def browser_push_payload(subscription)
    {
      message: JSON.generate(push_message),
      endpoint: subscription.subscription_attributes['endpoint'],
      p256dh: subscription.subscription_attributes['p256dh'],
      auth: subscription.subscription_attributes['auth'],
      vapid: {
        subject: push_url,
        public_key: VapidService.public_key,
        private_key: VapidService.private_key
      },
      ssl_timeout: 5,
      open_timeout: 5,
      read_timeout: 5
    }
  end

  def send_browser_push(subscription)
    return unless can_send_browser_push?(subscription)
    return remove_unsupported_browser_push(subscription) unless subscription.supported_browser_push_endpoint?

    WebPush.payload_send(**browser_push_payload(subscription))
    Rails.logger.info("Browser push sent to #{user.email} with title #{push_message[:title]}")
  rescue StandardError => e
    handle_browser_push_error(e, subscription)
  end

  def remove_unsupported_browser_push(subscription)
    Rails.logger.info "WebPush subscription #{subscription.id} removed: unsupported endpoint host"
    subscription.destroy!
  end

  def handle_browser_push_error(error, subscription)
    case error
    when WebPush::ExpiredSubscription, WebPush::InvalidSubscription, WebPush::Unauthorized
      Rails.logger.info "WebPush subscription expired: #{error.message}"
      subscription.destroy!
    when WebPush::TooManyRequests
      Rails.logger.warn "WebPush rate limited for #{user.email} on account #{notification.account.id}: #{error.message}"
    when Errno::ECONNRESET, Net::OpenTimeout, Net::ReadTimeout, Socket::ResolutionError
      Rails.logger.error "WebPush operation error: #{error.message}"
    else
      ChatwootExceptionTracker.new(error, account: notification.account).capture_exception
      true
    end
  end

  def send_fcm_push(subscription)
    return unless firebase_credentials_present?
    return unless subscription.fcm?

    fcm_service = Notification::FcmService.new(
      GlobalConfigService.load('FIREBASE_PROJECT_ID', nil), GlobalConfigService.load('FIREBASE_CREDENTIALS', nil)
    )
    fcm = fcm_service.fcm_client
    response = fcm.send_v1(fcm_options(subscription))
    remove_subscription_if_error(subscription, response)
  end

  def send_push_via_chatwoot_hub(subscription)
    return if firebase_credentials_present?
    return unless chatwoot_hub_enabled?
    return unless subscription.fcm?

    ChatwootHub.send_push(fcm_options(subscription))
  end

  def firebase_credentials_present?
    GlobalConfigService.load('FIREBASE_PROJECT_ID', nil) && GlobalConfigService.load('FIREBASE_CREDENTIALS', nil)
  end

  def chatwoot_hub_enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_PUSH_RELAY_SERVER', true))
  end

  def remove_subscription_if_error(subscription, response)
    if JSON.parse(response[:body])['results']&.first&.keys&.include?('error')
      subscription.destroy!
    else
      Rails.logger.info("FCM push sent to #{user.email} with title #{push_message[:title]}")
    end
  end

  def fcm_options(subscription)
    card = conversation_card_data(subscription)
    return { token: subscription.subscription_attributes['push_token'], data: card, android: fcm_android_options } if card

    {
      'token': subscription.subscription_attributes['push_token'],
      'data': fcm_data,
      'notification': fcm_notification,
      'android': fcm_android_options,
      'apns': fcm_apns_options,
      'fcm_options': {
        analytics_label: 'Label'
      }
    }
  end

  def conversation_card_data(subscription)
    attributes = subscription.subscription_attributes
    return unless ENV['CHATWOOT_ANDROID_CONVERSATION_CARDS'] == '1'
    return unless attributes['android_conversation_cards'] == 'v1' && attributes['devicePlatform'] == 'Android'
    return unless %w[assigned_conversation_new_message participating_conversation_new_message conversation_mention].include?(notification.notification_type)

    message = notification.secondary_actor
    return unless message.is_a?(Message) && message.conversation_id == conversation.id

    ids = [conversation.account_id, conversation.display_id, message.id, user.id]
    return unless ids.all? { |id| id.is_a?(Integer) && id.positive? } && message.created_at

    uri = URI.parse(push_url)
    return unless %w[http https].include?(uri.scheme) && uri.host && !uri.userinfo

    origin = "#{uri.scheme}://#{uri.host}"
    origin += ":#{uri.port}" if uri.port != uri.default_port
    title = conversation.contact&.name.presence || notification.push_message_title
    data = {
      cw_card: 'v1',
      cw_account: ids[0].to_s,
      cw_conversation: ids[1].to_s,
      cw_message: ids[2].to_s,
      cw_recipient: ids[3].to_s,
      cw_created_ms: (message.created_at.to_r * 1000).to_i.to_s,
      cw_title: title.to_s.byteslice(0, 256).to_s.scrub(''),
      cw_body: notification.push_message_body.to_s.byteslice(0, 2048).to_s.scrub(''),
      cw_origin: origin
    }
    return if data[:cw_title].blank? || data[:cw_body].blank?
    return if JSON.generate(data).bytesize > 3500

    data
  rescue URI::InvalidURIError
    nil
  end

  def fcm_data
    {
      payload: {
        data: {
          notification: notification.fcm_push_data
        }
      }.to_json
    }
  end

  def fcm_notification
    {
      title: notification.push_message_title,
      body: notification.push_message_body
    }
  end

  def fcm_android_options
    {
      priority: 'high'
    }
  end

  def fcm_apns_options
    {
      payload: {
        aps: {
          sound: 'default',
          category: Time.zone.now.to_i.to_s
        }
      }
    }
  end
end
