# Immutable snapshot of the installation license at one point in time.
#
# States: active, expiring (<= WARN_DAYS left), grace (past expires_at, inside grace_days),
# then the blocking ones: expired, not_yet_valid, missing, invalid, mismatch.
class Licensing::Installation::Status
  WARN_DAYS = 14
  OPERATIONAL = %w[active expiring grace].freeze

  attr_reader :state, :reason, :payload, :installation_id, :now

  def initialize(state:, installation_id:, now:, payload: nil, reason: nil)
    @state = state.to_s
    @installation_id = installation_id
    @now = now
    @payload = payload
    @reason = reason
  end

  def self.from_payload(payload, installation_id:, now:)
    starts = Time.iso8601(payload['not_before'])
    ends = Time.iso8601(payload['expires_at'])
    grace_ends = ends + payload['grace_days'].days
    state = if now < starts then 'not_yet_valid'
            elsif now < ends - WARN_DAYS.days then 'active'
            elsif now < ends then 'expiring'
            elsif now < grace_ends then 'grace'
            else
              'expired'
            end
    new(state: state, installation_id: installation_id, now: now, payload: payload)
  end

  def operational?
    OPERATIONAL.include?(state)
  end

  def license_id = payload&.dig('license_id')
  def customer = payload&.dig('customer')
  def plan = payload&.dig('plan')
  def features = Array(payload&.dig('features'))
  def limit(key) = payload&.dig('limits', key.to_s)
  def expires_at = payload && Time.iso8601(payload['expires_at'])
  def grace_ends_at = payload && (expires_at + payload['grace_days'].days)

  def feature?(key)
    features.include?('*') || features.include?(key.to_s)
  end

  def days_left
    expires_at && ((expires_at - now) / 1.day).ceil
  end

  def to_h
    {
      state: state, operational: operational?, reason: reason, installation_id: installation_id,
      license_id: license_id, customer: customer, plan: plan, features: features,
      limits: payload&.dig('limits'), expires_at: expires_at&.iso8601,
      grace_ends_at: grace_ends_at&.iso8601, days_left: days_left
    }
  end
end
