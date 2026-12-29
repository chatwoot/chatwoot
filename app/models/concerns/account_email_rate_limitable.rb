module AccountEmailRateLimitable
  extend ActiveSupport::Concern

  OUTBOUND_EMAIL_TTL = 25.hours.to_i
  EMAIL_LIMIT_CONFIG_KEY = 'ACCOUNT_EMAILS_LIMIT'.freeze
  CHANNEL_EMAIL_LIMIT_CONFIG_KEY = 'ACCOUNT_CHANNEL_EMAILS_LIMIT'.freeze
  MAX_CHANNEL_EMAIL_RECIPIENTS = 10

  def email_rate_limit
    account_limit || global_limit || default_limit
  end

  def emails_sent_today
    Redis::Alfred.get(email_count_cache_key).to_i
  end

  def email_transcript_enabled?
    true
  end

  def within_email_rate_limit?
    return true unless ChatwootApp.chatwoot_cloud?
    return true if emails_sent_today < email_rate_limit

    log_email_limit_reached
    false
  end

  def increment_email_sent_count
    Redis::Alfred.incr(email_count_cache_key).tap do |count|
      Redis::Alfred.expire(email_count_cache_key, OUTBOUND_EMAIL_TTL) if count == 1
    end
  end

  def reserve_email_send_capacity(count = 1)
    return true unless ChatwootApp.chatwoot_cloud?
    return true if reserve_capacity(email_count_cache_key, email_rate_limit, count)

    log_email_limit_reached
    false
  end

  def channel_email_rate_limited?
    false
  end

  def channel_email_limit_enforced?
    ChatwootApp.chatwoot_cloud? && channel_email_rate_limited?
  end

  def channel_email_rate_limit
    GlobalConfig.get(CHANNEL_EMAIL_LIMIT_CONFIG_KEY)[CHANNEL_EMAIL_LIMIT_CONFIG_KEY]&.to_i || default_limit
  end

  def channel_emails_sent_today
    Redis::Alfred.get(channel_email_count_cache_key).to_i
  end

  def within_channel_email_rate_limit?(count = 1)
    return true unless channel_email_limit_enforced?

    channel_emails_sent_today + count <= channel_email_rate_limit
  end

  def reserve_channel_email_send_capacity(count = 1)
    return true unless channel_email_limit_enforced?
    return true if reserve_capacity(channel_email_count_cache_key, channel_email_rate_limit, count)

    Rails.logger.warn("Account #{id} reached daily channel email limit of #{channel_email_rate_limit}. Sent: #{channel_emails_sent_today}")
    false
  end

  private

  def reserve_capacity(key, limit, count)
    loop do
      reservation = attempt_capacity_reservation(key, limit, count)
      return false if reservation == :limit_exceeded
      return true if reservation.present?
    end
  end

  def attempt_capacity_reservation(key, limit, count)
    Redis::Alfred.with do |redis|
      redis.watch(key) do
        current_count = redis.get(key).to_i
        if current_count + count > limit
          redis.unwatch
          next :limit_exceeded
        end

        redis.multi do |transaction|
          transaction.incrby(key, count)
          transaction.expire(key, OUTBOUND_EMAIL_TTL) if current_count.zero?
        end
      end
    end
  end

  def log_email_limit_reached
    Rails.logger.warn("Account #{id} reached daily email rate limit of #{email_rate_limit}. Sent: #{emails_sent_today}")
  end

  def email_count_cache_key
    @email_count_cache_key ||= format(
      Redis::Alfred::ACCOUNT_OUTBOUND_EMAIL_COUNT_KEY,
      account_id: id,
      date: Time.zone.today.to_s
    )
  end

  def channel_email_count_cache_key
    format(Redis::Alfred::ACCOUNT_OUTBOUND_CHANNEL_EMAIL_COUNT_KEY, account_id: id, date: Time.zone.today.to_s)
  end

  def account_limit
    self[:limits]&.dig('emails')&.to_i
  end

  def global_limit
    GlobalConfig.get(EMAIL_LIMIT_CONFIG_KEY)[EMAIL_LIMIT_CONFIG_KEY]&.to_i
  end

  def default_limit
    ChatwootApp.max_limit.to_i
  end
end
