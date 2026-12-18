# Installation-wide license for on-prem deployments.
#
# The vendor signs a license file (Ed25519) bound to this installation's id. It is enforced only
# when a public key ships with the build (config/licensing/ed25519_public.pem), so SaaS and
# development builds are unaffected and the partner cannot switch enforcement off with an env var.
#
# Time handling: enforcement uses max(now, high_water_at); the high-water mark is persisted, so
# winding the clock back never revives an expired license.
module Licensing::Installation # rubocop:disable Metrics/ModuleLength
  PUBLIC_KEYS_GLOB = Rails.root.join('config/licensing/*.pem').to_s
  CACHE_TTL = 60.seconds
  HIGH_WATER_WRITE_INTERVAL = 5.minutes
  ROLLBACK_TOLERANCE = 1.hour

  CHANNEL_FEATURES = {
    'web_widget' => 'channel_website', 'email' => 'channel_email', 'facebook_page' => 'channel_facebook',
    'instagram' => 'channel_instagram', 'tiktok' => 'channel_tiktok', 'zalo_oa' => 'channel_zalo_oa',
    'zalo_personal' => 'channel_zalo_personal', 'phone' => 'channel_phone', 'voice' => 'channel_voice'
  }.freeze

  # Metrics surfaced in the dashboard banner once usage gets close to (or hits) their license
  # limit. Separate from `check!`, which already blocks the action itself — this only warns ahead
  # of that, from account/agent/inbox creation and message sending, which never call `banner`.
  QUOTA_METRICS = %w[accounts agents inboxes messages].freeze
  QUOTA_WARN_RATIO = 0.9

  class << self # rubocop:disable Metrics/ClassLength
    # Every *.pem under config/licensing is a trusted vendor public key (more than one allows key
    # rotation: ship the new key next to the old one, then retire the old one in a later release).
    def public_key_pems
      unless @public_key_loaded
        @public_key_pems = Dir[PUBLIC_KEYS_GLOB].map { |path| File.read(path) }
        @public_key_loaded = true
      end
      @public_key_pems
    end

    # Test hook. Accepts one PEM, an array, or nil (no keys, enforcement off).
    def public_key_pem=(pem)
      @public_key_pems = Array(pem)
      @public_key_loaded = true
    end

    def enabled?
      public_key_pems.any?
    end

    def installation_id
      InstallationState.instance.installation_id
    end

    # Cached for CACHE_TTL; the hourly job and install! force a refresh.
    def status
      return @status if @status && @status_at && Time.current - @status_at < CACHE_TTL

      refresh_status!
    end

    def refresh_status!
      @status = build_status
      @status_at = Time.current
      @status
    end

    def reset_cache!
      @status = @status_at = nil
    end

    # Small payload for the agent dashboard banner; nil when there is nothing to warn about.
    def banner
      return nil unless enabled?

      current = status
      expiry = expiry_banner(current)
      quotas = quota_alerts(current)
      return nil if expiry.nil? && quotas.empty?

      (expiry || {}).merge(quotas: quotas)
    end

    # Metrics at or near their license limit (QUOTA_WARN_RATIO), independent of expiry state.
    # Unlimited metrics (nil limit) and a limit of 0 (fully disabled, not a "near limit" case —
    # `check!` already blocks every attempt) are never included.
    def quota_alerts(current = status)
      return [] unless enabled? && current.operational?

      QUOTA_METRICS.filter_map { |metric| quota_alert(metric, current) }
    end

    def operational?
      !enabled? || status.operational?
    end

    def feature?(key)
      !enabled? || (status.operational? && status.feature?(key))
    end

    def limit(key)
      enabled? ? status.limit(key) : nil
    end

    # Verifies and stores a license. Returns the new status; raises Token::Invalid on rejection.
    def install!(token, source: 'manual')
      raise Licensing::Installation::Token::Invalid, 'licensing is not enabled in this build' unless enabled?

      state = InstallationState.instance
      payload = Licensing::Installation::Token.verify(token, public_key_pems)
      reject_unless_installable!(state, payload)

      state.update!(license_token: token.strip, license_id: payload['license_id'], license_issued_at: Time.iso8601(payload['issued_at']))
      InstallationLicenseEvent.record!('license_installed', license_id: payload['license_id'],
                                                            data: { source: source, customer: payload['customer'], plan: payload['plan'],
                                                                    expires_at: payload['expires_at'], issued_at: payload['issued_at'] })
      refresh_status!
    end

    # Account creation is vendor-only: it must run inside this block (rake task / console).
    def provision
      previous = Thread.current[:installation_provisioning]
      Thread.current[:installation_provisioning] = true
      yield
    ensure
      Thread.current[:installation_provisioning] = previous
    end

    def provisioning?
      Thread.current[:installation_provisioning] == true
    end

    def month_start(now = Time.current)
      now.utc.to_date.beginning_of_month
    end

    def messages_used
      InstallationUsageCounter.used(metric: 'messages', period_start: month_start)
    end

    def consume!(metric, amount = 1)
      return unless enabled? && amount.to_i.positive?

      InstallationUsageCounter.add!(metric: metric, period_start: month_start, amount: amount)
    end

    def usage
      { accounts: Account.count, agents: AccountUser.count, inboxes: Inbox.count, messages: messages_used }
    end

    # Single decision point used by Guard, models and the middleware. Raises a License exception.
    def check!(action, **opts)
      return true unless enabled?

      current = status
      unless operational_or_bootstrapping?(current)
        raise CustomExceptions::License::InstallationInvalid.new(state: current.state,
                                                                 reason: current.reason)
      end

      case action
      when :create_account then check_account!
      when :add_agent then check_count!('agents', AccountUser.count)
      when :create_inbox then check_inbox!(opts[:channel_type])
      when :send_message then check_count!('messages', messages_used)
      end
      true
    end

    private

    def expiry_banner(current)
      return nil unless %w[expiring grace].include?(current.state)

      { state: current.state, days_left: current.days_left, grace_ends_at: current.grace_ends_at&.to_date&.iso8601 }
    end

    def quota_alert(metric, current)
      limit = current.limit(metric)
      return nil if limit.nil? || limit <= 0

      used = usage[metric.to_sym].to_i
      return nil if used.to_f / limit < QUOTA_WARN_RATIO

      { metric: metric, used: used, limit: limit, at_limit: used >= limit }
    end

    def build_status # rubocop:disable Metrics/AbcSize
      now = Time.current
      state = InstallationState.instance
      effective = track_clock!(state, now)
      return blocking('missing', state, effective, 'no license installed') if state.license_token.blank?

      payload = Licensing::Installation::Token.verify(state.license_token, public_key_pems)
      unless payload['installation_id'] == state.installation_id
        return blocking('mismatch', state, effective,
                        'license issued for another installation')
      end

      bad = Licensing::Installation::Fingerprint.mismatches(payload['binding'])
      return blocking('mismatch', state, effective, "environment mismatch: #{bad.join(', ')}") if bad.any?

      Licensing::Installation::Status.from_payload(payload, installation_id: state.installation_id, now: effective)
    rescue Licensing::Installation::Token::Invalid => e
      blocking('invalid', state, now, e.message)
    rescue ActiveRecord::ActiveRecordError => e
      # Never take the app down because the licensing tables are unreachable (e.g. mid-migration).
      Rails.logger.error("[licensing:installation] state unavailable: #{e.class}: #{e.message}")
      Licensing::Installation::Status.new(state: 'active', installation_id: nil, now: now, reason: 'state unavailable')
    end

    def blocking(state, record, now, reason)
      Licensing::Installation::Status.new(state: state, installation_id: record&.installation_id, now: now, reason: reason)
    end

    # Returns the effective time (never earlier than the high-water mark) and persists the mark.
    def track_clock!(state, now)
      mark = state.high_water_at
      if mark && now < mark - ROLLBACK_TOLERANCE
        flag_rollback!(state, now, mark)
        return mark
      end
      state.update_columns(high_water_at: now, updated_at: now) if mark.nil? || now > mark + HIGH_WATER_WRITE_INTERVAL # rubocop:disable Rails/SkipsModelValidations
      [now, mark].compact.max
    end

    def flag_rollback!(state, now, mark)
      return if state.rollback_detected_at && state.rollback_detected_at > 1.hour.ago

      state.update_columns(rollback_detected_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
      InstallationLicenseEvent.record!('clock_rollback', license_id: state.license_id,
                                                         data: { system_time: now.iso8601, high_water: mark.iso8601 })
      Rails.logger.warn("[licensing:installation] clock moved back: system=#{now.iso8601} high_water=#{mark.iso8601}")
    end

    # Bootstrapping: before any license has ever been installed, the vendor's own onboarding flow
    # (Installation::OnboardingController, wrapped in `provision`) still needs to create the first
    # account AND its first admin AccountUser (AccountBuilder does both, so this covers
    # :create_account and :add_agent alike) — there is nothing to protect yet, and the operator
    # cannot get a license without first reaching this installation's id. Every other action
    # (never run from inside `provision`, which only wraps account/agent provisioning) is
    # unaffected. Once a license has existed (even one that is now expired, invalid or
    # mismatched), this no longer applies and every action is blocked the same as always.
    def operational_or_bootstrapping?(current)
      current.operational? || (provisioning? && current.state == 'missing')
    end

    def reject_unless_installable!(state, payload)
      unless payload['installation_id'] == state.installation_id
        raise Licensing::Installation::Token::Invalid, 'license was issued for a different installation_id'
      end

      bad = Licensing::Installation::Fingerprint.mismatches(payload['binding'])
      raise Licensing::Installation::Token::Invalid, "license is bound to another environment (#{bad.join(', ')})" if bad.any?

      issued = Time.iso8601(payload['issued_at'])
      return unless state.license_issued_at && issued < state.license_issued_at

      raise Licensing::Installation::Token::Invalid, 'a newer license is already installed'
    end

    def check_account!
      raise CustomExceptions::License::InstallationInvalid.new(state: 'provisioning_required') unless provisioning?

      check_count!('accounts', Account.count)
    end

    def check_count!(metric, used)
      limit = status.limit(metric)
      return if limit.nil? || used < limit

      raise CustomExceptions::License::QuotaExceeded.new(metric: metric, limit: limit, used: used)
    end

    def check_inbox!(channel_type)
      check_count!('inboxes', Inbox.count)
      key = Licensing::Guard.channel_key(channel_type)
      feature = CHANNEL_FEATURES[key]
      return if feature.nil? || status.feature?(feature)

      raise CustomExceptions::License::FeatureNotIncluded.new(channel: key, limit: 0, used: 0)
    end
  end
end
