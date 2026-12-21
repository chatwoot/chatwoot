# Netvy does not use these modules, so accounts run without them. A custom installation name makes the
# dashboard honor account feature flags, which hides the matching menu entries.
# ConfigLoader runs after migrations and only adds missing entries, so the stored defaults are updated here;
# config/features.yml and config/installation_config.yml carry the same values for fresh installations.
# Each batch commits independently to avoid holding locks across the entire account base.
class ApplyNetvyAccountDefaults < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  INSTALLATION_NAME = 'Netvy'.freeze
  DISABLED_FEATURES = %w[captain_integration companies campaigns help_center].freeze

  def up
    set_installation_name
    disable_feature_defaults

    DISABLED_FEATURES.each do |feature|
      flag = :"feature_#{feature}"
      Account.public_send(flag).in_batches(of: 1000) do |batch|
        # FlagShihTzu preserves unrelated flags; bulk updates avoid per-account validations and callbacks.
        batch.update_all(Account.set_flag_sql(flag, false)) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  def down
    # Preserve account feature settings and branding when rolling back the application.
  end

  private

  def set_installation_name
    config = InstallationConfig.find_or_initialize_by(name: 'INSTALLATION_NAME')
    config.update!(value: INSTALLATION_NAME)
    GlobalConfig.invalidate_cache('INSTALLATION_NAME')
  end

  def disable_feature_defaults
    entries = Featurable::FEATURE_LIST.select { |feature| DISABLED_FEATURES.include?(feature['name']) }
    config = InstallationConfig.find_or_initialize_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS')
    others = Array(config.value).reject { |feature| DISABLED_FEATURES.include?(feature['name']) }
    config.update!(value: others + entries.map { |entry| entry.merge('enabled' => false) })
  end
end
