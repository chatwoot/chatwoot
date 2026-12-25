# Stripe rejects automatic tax until it knows where the customer is, and at signup it only has a name and email. So tax is
# turned on once a card or an address gives Stripe a location. Stripe then charges it only where we are registered.
class Enterprise::Billing::AutomaticTaxService
  # The other two are unrecognized_location, and failed for a temporary Stripe error. Both are tried again on the next event.
  LOCATED_STATUSES = %w[supported not_collecting].freeze

  pattr_initialize [:account!]

  def perform
    return unless customer_located?

    Stripe::Subscription.list(customer: stripe_customer_id, automatic_tax: { enabled: false }).data.each do |subscription|
      Stripe::Subscription.update(subscription.id, automatic_tax: { enabled: true })
    end
  end

  private

  def customer_located?
    customer = Stripe::Customer.retrieve({ id: stripe_customer_id, expand: ['tax'] })
    LOCATED_STATUSES.include?(customer.to_hash.dig(:tax, :automatic_tax))
  end

  def stripe_customer_id
    account.custom_attributes['stripe_customer_id']
  end
end
