# Stripe Tax refuses to create or finalize a taxed subscription or invoice for a customer it can't place, and our
# customers start with only a name and email, so tax is turned on for a customer once Stripe recognizes their location.
# Stripe then charges tax only where we hold a registration in Stripe Tax, and charges nothing elsewhere.
class Enterprise::Billing::AutomaticTaxService
  # Stripe reports unrecognized_location, or failed for a temporary error, when it can't place the customer.
  LOCATED_STATUSES = %w[supported not_collecting].freeze

  pattr_initialize [:customer!]

  def self.retrieve_customer(stripe_customer_id)
    Stripe::Customer.retrieve({ id: stripe_customer_id, expand: ['tax'] })
  end

  def enabled?
    LOCATED_STATUSES.include?(customer['tax']&.[]('automatic_tax'))
  end

  # Turning tax on changes nothing already invoiced: Stripe adds it from the subscription's next invoice. Stripe lists every
  # subscription that isn't cancelled, so a past-due one whose card is being replaced is included.
  def enable_on_subscriptions
    return unless enabled?

    Stripe::Subscription.list(customer: customer.id, limit: 100).data.each do |subscription|
      next if subscription.automatic_tax.enabled

      Stripe::Subscription.update(subscription.id, automatic_tax: { enabled: true })
    end
  end
end
