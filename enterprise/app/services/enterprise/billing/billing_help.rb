module Enterprise::Billing::BillingHelp
  CONFIG_NAME = 'BILLING_HELP'.freeze
  ACCOUNT_FLAG = 'billing_help_enabled'.freeze
  DEFAULT_LOCALE = 'en'.freeze

  module_function

  def for_account(account)
    return unless account.custom_attributes[ACCOUNT_FLAG] == true

    translations = configured_translations
    return if translations.blank?

    locales = [Current.user&.ui_settings&.dig('locale'), account.locale, DEFAULT_LOCALE]
    translations.values_at(*locales).compact.first
  end

  def configured_translations
    value = InstallationConfig.find_by(name: CONFIG_NAME)&.value
    JSON.parse(value) if value.present?
  end

  def valid_translations?(value)
    translations = JSON.parse(value)
    translations.is_a?(Hash) && translations.values.all?(String)
  rescue JSON::ParserError, TypeError
    false
  end
end
