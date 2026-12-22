class Webhooks::ZaloOaEventsJob < MutexApplicationJob
  queue_as :low
  # Retry budget (19 × 2s = 38s) must exceed the 30s lock TTL set in `perform`, otherwise a
  # webhook arriving just after the lock is taken can exhaust retries and silently drop its message.
  retry_on LockAcquisitionError, wait: 2.seconds, attempts: 20

  # Delivery receipts for messages the OA sent (ZBS templates and CS messages). Unlike other user_*
  # events, the OA is the sender here and the recipient is the user (a phone number for ZBS).
  DELIVERY_EVENTS = %w[user_received_message].freeze

  # ZBS template review results.
  TEMPLATE_STATUS_EVENT = 'change_template_status'.freeze
  TEMPLATE_STATUSES = { 'PENDING_REVIEW' => :pending_review, 'ENABLE' => :enabled, 'REJECT' => :rejected, 'DISABLE' => :disabled }.freeze

  # Customer answers to ZBS templates: quick-response buttons and service ratings.
  TEMPLATE_RESPONSE_EVENTS = %w[user_click_response_button user_feedback].freeze

  # Members joining or leaving a GMF group chat.
  GROUP_MEMBERSHIP_EVENTS = %w[user_join_group user_out_group].freeze

  # Follower and tag events from the OA management webhooks.
  FOLLOWER_EVENTS = %w[follow unfollow add_user_to_tag remove_user_from_tag].freeze

  # Management events (follow, tags, template review) carry the OA id at the top level; message
  # events identify it as sender or recipient.
  def self.oa_id(params)
    return params[:oa_id].to_s if params[:oa_id].present?

    event_name = params[:event_name].to_s
    oa_is_recipient = event_name.start_with?('user_') && DELIVERY_EVENTS.exclude?(event_name)
    (oa_is_recipient ? params.dig(:recipient, :id) : params.dig(:sender, :id)).to_s
  end

  def perform(params = {})
    params = params.with_indifferent_access
    channel = find_channel(params)
    return if channel.blank? || channel.inbox.blank?

    event_name = params[:event_name].to_s
    service = event_service(event_name)
    return service.new(inbox: channel.inbox, params: params).perform if service

    case event_name
    when *DELIVERY_EVENTS then mark_delivered(channel.inbox, params)
    when TEMPLATE_STATUS_EVENT then update_template_status(channel, params)
    else receive_message(channel, params)
    end
  end

  private

  def event_service(event_name)
    return ZaloOa::SharedInfoService if event_name == 'user_submit_info'
    return ZaloOa::Zbs::TemplateResponseService if TEMPLATE_RESPONSE_EVENTS.include?(event_name)

    return ZaloOa::GroupMembershipService if GROUP_MEMBERSHIP_EVENTS.include?(event_name)

    ZaloOa::FollowEventService if FOLLOWER_EVENTS.include?(event_name)
  end

  def receive_message(channel, params)
    # Serialize per (inbox, user) so the first event creates the conversation and the rest append.
    # 30s TTL covers the attachment download; the 1s default expires mid-processing.
    key = format(::Redis::Alfred::ZALO_OA_MESSAGE_MUTEX, inbox_id: channel.inbox.id, user_id: user_id(params))
    with_lock(key, 30.seconds) do
      ZaloOa::IncomingMessageService.new(inbox: channel.inbox, params: params).perform
    end
  end

  def find_channel(params)
    oa_id = self.class.oa_id(params)
    Channel::ZaloOa.find_by(oa_id: oa_id) if oa_id.present?
  end

  # A receipt can only move a sent message forward; a failed or already-read message keeps its status.
  def mark_delivered(inbox, params)
    message = inbox.messages.outgoing.find_by(source_id: params.dig(:message, :msg_id).to_s)
    message.update!(status: :delivered) if message&.sent?
  end

  # Records Zalo's review result on the template designed in miConnect, and refreshes the inbox's
  # template list so a newly enabled template can be sent right away.
  def update_template_status(channel, params)
    status = TEMPLATE_STATUSES[params.dig(:status, :new_status).to_s]
    design = ZbsTemplateDesign.find_by(inbox: channel.inbox, zalo_template_id: params[:template_id].to_s)
    design&.update!(status: status, rejection_reason: params[:reason].presence) if status
    ZaloOa::Zbs::TemplateSyncService.new(channel: channel).perform
  end

  # The thread a message belongs to: the user, or the group for group chat events (always the recipient).
  def user_id(params)
    event_name = params['event_name'].to_s
    event_name.start_with?('user_') && event_name.exclude?('_group_') ? params.dig('sender', 'id') : params.dig('recipient', 'id')
  end
end
