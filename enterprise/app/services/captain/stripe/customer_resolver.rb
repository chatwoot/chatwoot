# The Stripe customers whose email is the one the customer verified. Stripe's list endpoint matches an email exactly,
# including its case, and works in every country. Stripe Search also finds an email saved in another case, but Stripe
# does not offer it everywhere and its index lags behind new customers, so it only adds to the list result.
class Captain::Stripe::CustomerResolver
  PAGE_SIZE = 100

  def initialize(email:, options:)
    @email = email
    @options = options
  end

  def perform
    (listed + searched).uniq(&:id).select { |customer| customer.email&.casecmp?(@email) }
  end

  private

  def listed
    ::Stripe::Customer.list({ email: @email, limit: PAGE_SIZE }, @options).data
  end

  def searched
    escaped_email = @email.gsub(/["\\]/) { |char| "\\#{char}" }
    ::Stripe::Customer.search({ query: "email:\"#{escaped_email}\"", limit: PAGE_SIZE }, @options).data
  rescue ::Stripe::InvalidRequestError, ::Stripe::PermissionError => e
    Rails.logger.info("[Captain::Stripe] customer search unavailable, using the list result only: #{e.class} #{e.code}")
    []
  end
end
