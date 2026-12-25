## Pulls one account's Perfex CRM into that account. The scheduler calls it without an account,
## which fans out one job per account that has connected its own CRM (see Crm::Perfex::Config).
class Crm::Perfex::SyncContactsJob < ApplicationJob
  queue_as :scheduled_jobs

  LOCK_KEY = 'crm:perfex:directory-sync:lock:%<account_id>s'.freeze
  LOCK_TTL = 15.minutes
  WATERMARK_KEY = 'crm:perfex:contact-watermark:%<account_id>s'.freeze

  def self.lock_key(account_id)
    format(LOCK_KEY, account_id: account_id)
  end

  def self.running?(account_id)
    Redis::Alfred.exists?(lock_key(account_id))
  end

  # `full` re-syncs every CRM contact (updates existing ones too); `incremental` only
  # creates contacts whose CRM id is above the account's watermark.
  def perform(mode = 'full', account_id = nil)
    return enqueue_configured_accounts(mode) if account_id.blank?

    @account = Account.find_by(id: account_id)
    @config = Crm::Perfex::Config.for(@account)
    return unless @config.configured?

    acquired = Redis::Alfred.set(self.class.lock_key(@account.id), '1', nx: true, ex: LOCK_TTL)
    return unless acquired

    @lock_acquired = true
    sync(mode.to_s == 'incremental')
  rescue Crm::Perfex::Api::BaseClient::ApiError => e
    Rails.logger.error "Crm::Perfex::SyncContactsJob failed for account #{account_id}: #{e.message}"
  ensure
    Redis::Alfred.delete(self.class.lock_key(@account.id)) if @lock_acquired
  end

  private

  def enqueue_configured_accounts(mode)
    Crm::Perfex::Config.configured_accounts.each do |account|
      self.class.perform_later(mode.to_s, account.id)
    end
  end

  def sync(incremental)
    contacts_cache = Crm::Perfex::DirectoryCacheService.new(@config.contact_client, account_id: @account.id)
    contacts_cache.refresh!
    customers_cache = Crm::Perfex::CustomerDirectoryCacheService.new(@config.customer_client, account_id: @account.id)
    customers_cache.refresh!

    Crm::Perfex::CompanySyncService.new(@account).sync(customers_cache.fetch_all)
    sync_contacts(contacts_cache.fetch_all, incremental)

    unmatched = @account.contacts.where("additional_attributes -> 'external' ->> 'perfex_contact_id' IS NULL")
    return if unmatched.none?

    Crm::Perfex::ContactMatcherService.new(@config).match_all(unmatched)
  end

  def sync_contacts(perfex_contacts, incremental)
    max_id = perfex_contacts.map { |contact| contact['id'].to_i }.max
    batch = incremental ? perfex_contacts.select { |contact| contact['id'].to_i > watermark } : perfex_contacts
    Crm::Perfex::ContactSyncService.new(@account).sync(batch)
    Redis::Alfred.set(format(WATERMARK_KEY, account_id: @account.id), max_id) if max_id
  end

  def watermark
    Redis::Alfred.get(format(WATERMARK_KEY, account_id: @account.id)).to_i
  end
end
