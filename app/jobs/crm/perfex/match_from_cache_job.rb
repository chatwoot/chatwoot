class Crm::Perfex::MatchFromCacheJob < ApplicationJob
  queue_as :default

  def perform(contact_id)
    contact = Contact.find_by(id: contact_id)
    return if contact.nil? || contact.additional_attributes.dig('external', 'perfex_contact_id').present?

    # Only the contact's own account CRM may be matched against.
    config = Crm::Perfex::Config.for(contact.account)
    return unless config.configured?

    cached = Crm::Perfex::DirectoryCacheService.new(account_id: contact.account_id).peek
    return if cached.blank?

    Crm::Perfex::ContactMatcherService.new(config).match_one(contact, cached)
  rescue Crm::Perfex::Api::BaseClient::ApiError => e
    Rails.logger.error "Crm::Perfex::MatchFromCacheJob failed for contact #{contact_id}: #{e.message}"
  end
end
