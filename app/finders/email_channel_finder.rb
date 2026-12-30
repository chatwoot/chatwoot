class EmailChannelFinder
  include EmailHelper

  def initialize(email_object)
    @email_object = email_object
  end

  # A forward address is generated for exactly one inbox, so a match on it wins over a match on an inbox address
  def perform
    find_channel_by(:forward_to_email) || find_channel_by(:email)
  end

  private

  def find_channel_by(column)
    channel_from_primary_recipients(column) || channel_from_bcc_recipients(column)
  end

  def channel_from_primary_recipients(column)
    primary_recipient_emails.each do |email|
      channel = channel_from_email(column, email)
      return channel if channel.present?
    end

    nil
  end

  def channel_from_bcc_recipients(column)
    bcc_recipient_emails.each do |email|
      channel = channel_from_email(column, email)

      # Skip if BCC processing is disabled for this account
      next if channel && !allow_bcc_processing?(channel.account_id)

      return channel if channel.present?
    end

    nil
  end

  def primary_recipient_emails
    (envelope_recipient_emails + @email_object.to.to_a + @email_object.cc.to_a).flatten.compact_blank
  end

  # The mail gem returns an array when the header is repeated, which happens when several servers relay the mail
  def envelope_recipient_emails
    Array.wrap(@email_object['X-Original-To']).map(&:value)
  end

  def bcc_recipient_emails
    @email_object.bcc.to_a.flatten.compact
  end

  def channel_from_email(column, email)
    Channel::Email.with_address(column, normalize_email_with_plus_addressing(email)).first
  end

  def bcc_processing_skipped_accounts
    config_value = GlobalConfigService.load('SKIP_INCOMING_BCC_PROCESSING', '')
    return [] if config_value.blank?

    config_value.split(',').map(&:to_i)
  end

  def allow_bcc_processing?(account_id)
    bcc_processing_skipped_accounts.exclude?(account_id)
  end
end
