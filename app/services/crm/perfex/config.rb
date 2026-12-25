## Per-account Perfex connection settings. Each account connects its own CRM from
## Settings → Integrations → Perfex CRM, which stores the URL, API key and department in an
## `Integrations::Hook` (app_id `perfex`). Nothing here is installation-wide, so one tenant's
## CRM can never be read or written on behalf of another tenant.
class Crm::Perfex::Config
  APP_ID = 'perfex'.freeze
  FEATURE_FLAG = 'crm_perfex_sync'.freeze

  attr_reader :account

  def self.for(account)
    new(account)
  end

  # Accounts that have an enabled Perfex hook, the feature on and both URL and key filled in.
  def self.configured_accounts
    account_ids = Integrations::Hook.enabled.where(app_id: APP_ID).select(:account_id)
    Account.where(id: account_ids).find_each.select { |account| new(account).configured? }
  end

  def initialize(account)
    @account = account
  end

  def configured?
    account.present? && account.feature_enabled?(FEATURE_FLAG) && system_url.present? && api_key.present?
  end

  # URI.join drops the last path segment unless the base ends with a slash.
  def system_url
    url = settings['system_url'].to_s.strip
    return '' if url.blank?

    url.end_with?('/') ? url : "#{url}/"
  end

  def api_key
    settings['api_key'].to_s.strip
  end

  def department_id
    settings['department_id'].to_s.strip
  end

  def contact_client
    Crm::Perfex::Api::ContactClient.new(base_url: system_url, api_key: api_key)
  end

  def customer_client
    Crm::Perfex::Api::CustomerClient.new(base_url: system_url, api_key: api_key)
  end

  def ticket_client
    Crm::Perfex::Api::TicketClient.new(base_url: system_url, api_key: api_key)
  end

  private

  def settings
    @settings ||= hook&.settings || {}
  end

  def hook
    return if account.blank?

    account.hooks.enabled.find_by(app_id: APP_ID)
  end
end
