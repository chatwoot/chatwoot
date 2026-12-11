module Enterprise::Concerns::IntegrationsHook
  extend ActiveSupport::Concern

  included do
    before_destroy :clear_monitor_slack_channels, if: :slack?
    validate :validate_captain_stripe_settings, if: -> { app_id == 'stripe' && settings_changed? }
    after_update_commit :audit_captain_stripe_settings, if: -> { app_id == 'stripe' && saved_change_to_settings? }
  end

  private

  # A saved channel belongs to the disconnected workspace, so it must not carry over to the next connection.
  def clear_monitor_slack_channels
    ConversationMonitors::Monitor.where(account_id: account_id).update_all(slack_channel_id: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  def validate_captain_stripe_settings
    Captain::Stripe::Settings.errors_for(settings[Captain::Stripe::Settings::KEY]).each do |message|
      errors.add(:settings, "captain #{message}")
    end
  end

  # These settings decide whether Captain can refund money, so every change to them is kept in the audit log.
  # A token refresh or a reconnect changes other settings keys and is not recorded.
  def audit_captain_stripe_settings
    before, after = saved_change_to_settings.map { |value| (value || {})[Captain::Stripe::Settings::KEY] }
    return if before == after

    Enterprise::AuditLog.create(
      auditable_id: id, auditable_type: 'Integrations::Hook', action: 'update',
      associated_id: account_id, associated_type: 'Account',
      audited_changes: { 'captain_stripe_settings' => [before, after] }
    )
  end
end
