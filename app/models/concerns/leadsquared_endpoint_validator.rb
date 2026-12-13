class LeadsquaredEndpointValidator < ActiveModel::Validator
  def validate(record)
    endpoint_url = endpoint_url(record.settings)
    return if endpoint_url.blank? || endpoint_url == endpoint_url(record.settings_in_database)
    return if Crm::Leadsquared::Api::BaseClient.valid_endpoint_url?(endpoint_url)

    record.errors.add(:base, I18n.t('errors.leadsquared.invalid_endpoint_url'))
  end

  private

  def endpoint_url(settings)
    settings&.dig('endpoint_url') || settings&.dig(:endpoint_url)
  end
end
