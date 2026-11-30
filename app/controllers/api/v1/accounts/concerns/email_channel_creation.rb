module Api::V1::Accounts::Concerns::EmailChannelCreation
  extend ActiveSupport::Concern

  private

  def validate_new_email_channel
    return unless params.dig(:channel, :type) == 'email'

    attributes = permitted_params(Channel::Email::EDITABLE_ATTRS)[:channel].except(:type)
    channel_data = Channel::Email.new(attributes).attributes.with_indifferent_access
    validate_imap(channel_data)
    validate_smtp(channel_data)
  rescue StandardError => e
    render json: { message: e }, status: :unprocessable_entity
  end

  def enqueue_initial_imap_fetch
    return unless @inbox.channel.is_a?(Channel::Email)
    return unless @inbox.channel.imap_fetchable?

    ::Inboxes::FetchImapEmailsJob.perform_later(@inbox.channel)
  end

  def defer_imap_fetch_for_setup(channel)
    return unless channel.is_a?(Channel::Email) && channel.imap_enabled?
    return unless ActiveModel::Type::Boolean.new.cast(params[:defer_imap_fetch])

    channel.provider_config = { 'imap_setup_pending' => true }
  end
end
