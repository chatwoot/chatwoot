module Integrations::Openai::KeyValidator
  TIMEOUT_SECONDS = 5

  # Returns :valid, :invalid, or :unverified. A transient failure is reported as
  # :unverified so callers that guard saves can stay permissive while callers
  # that need a definite answer can tell it apart from a key that was accepted.
  def self.status(api_key)
    return :invalid if api_key.blank?

    connection = Faraday.new do |f|
      f.options.timeout = TIMEOUT_SECONDS
      f.options.open_timeout = TIMEOUT_SECONDS
    end

    response = connection.get("#{api_base}/models") do |req|
      req.headers['Authorization'] = "Bearer #{api_key}"
    end

    response.status == 401 ? :invalid : :valid
  rescue Faraday::Error => e
    Rails.logger.warn("[openai-key-validator] #{e.class}: #{e.message}")
    :unverified
  end

  def self.valid?(api_key)
    status(api_key) != :invalid
  end

  def self.api_base
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || 'https://api.openai.com/'
    "#{endpoint.chomp('/')}/v1"
  end
end
