# What Captain reads from Stripe for the verified customer: payments, invoices and subscriptions. Every read is made
# per customer ID found for the verified email, so a record of another customer is never returned.
class Captain::Stripe::Billing
  RECENT_LIMIT = 10
  PAGE_SIZE = 100
  # The refund count reads every payment across matching customers. Past these caps, it cannot be trusted in one call.
  MAX_CUSTOMERS = 20
  MAX_PAYMENTS = 1000
  NOT_OWNED = 'No payment with that ID belongs to the customer who verified their email. Use only a payment ID that the ' \
              'payment list returned in this conversation. Nothing was sent to Stripe.'.freeze
  TOO_MANY_PAYMENTS = 'This customer has too many payments to check the refund rules here. Nothing was sent to Stripe. ' \
                      'Offer to connect the customer with a support agent.'.freeze

  def initialize(session)
    @session = session
  end

  def payments(include_id: true)
    recent_charges.map { |charge| payment_details(charge, include_id: include_id) }
  end

  # The recent payments Captain may refund under the limits. Raises when the customer reached the refund count.
  def refundable_payments(limits)
    Captain::Stripe::RefundRules.new(limits: limits, charge: nil, billing: self).check_count!
    recent_charges.select do |charge|
      Captain::Stripe::RefundRules.new(limits: limits, charge: charge, billing: self).check_payment!
      true
    rescue Captain::Stripe::Refused
      false
    end
  end

  def invoices
    each_customer { |customer_id| ::Stripe::Invoice.list({ customer: customer_id, limit: RECENT_LIMIT }, options).data }
      .map { |invoice| invoice_details(invoice) }
  end

  def subscriptions
    records = []
    has_more = false
    @session.customer_ids.each do |customer_id|
      customer_records, customer_has_more = customer_subscriptions(customer_id)
      records.concat(customer_records)
      has_more ||= customer_has_more
    end
    products = product_names_for(records)
    { subscriptions: records.map { |subscription| subscription_details(subscription, products) }, has_more: has_more }
  end

  # The payment, only when Stripe says it belongs to one of the verified customers. An ID the model invented, or one
  # the customer pasted from another account, is refused the same way as an ID that does not exist.
  def owned_payment(payment_id)
    charge = ::Stripe::Charge.retrieve(payment_id, options)
    customer_id = charge.customer.is_a?(String) ? charge.customer : charge.customer&.id
    raise Captain::Stripe::Refused, NOT_OWNED unless customer_id.present? && @session.customer_ids.include?(customer_id)

    charge
  rescue ::Stripe::InvalidRequestError => e
    raise unless e.code == 'resource_missing'

    raise Captain::Stripe::Refused, NOT_OWNED
  end

  # Refunds made to the verified customer since the given time, counted by the date of the refund. A refund can be
  # made on an old payment, so every payment is read, a page at a time, bounded across all matching customers.
  def refunds_since(time)
    raise Captain::Stripe::Refused, TOO_MANY_PAYMENTS if @session.customer_ids.size > MAX_CUSTOMERS

    seen = 0
    @session.customer_ids.sum do |customer_id|
      count = 0
      ::Stripe::Charge.list({ customer: customer_id, limit: PAGE_SIZE, expand: ['data.refunds'] }, options).auto_paging_each do |charge|
        seen += 1
        raise Captain::Stripe::Refused, TOO_MANY_PAYMENTS if seen > MAX_PAYMENTS

        count += recent_refunds(charge, time) if charge.amount_refunded.positive?
      end
      count
    end
  end

  private

  def options
    @session.options
  end

  def recent_charges
    charges = each_customer { |customer_id| ::Stripe::Charge.list({ customer: customer_id, limit: RECENT_LIMIT }, options).data }
    return charges unless @session.customer_ids.many?

    charges.each_with_index.sort_by { |charge, index| [-charge.created.to_i, index] }.map(&:first)
  end

  def each_customer(&)
    @session.customer_ids.flat_map(&)
  end

  def customer_subscriptions(customer_id)
    current_page = ::Stripe::Subscription.list({ customer: customer_id, limit: RECENT_LIMIT }, options)
    all_page = ::Stripe::Subscription.list({ customer: customer_id, status: 'all', limit: RECENT_LIMIT }, options)
    combined = (current_page.data + all_page.data).uniq(&:id)
    has_more = current_page.try(:has_more) == true || all_page.try(:has_more) == true || combined.size > RECENT_LIMIT
    [combined.first(RECENT_LIMIT), has_more]
  end

  def product_names_for(subscriptions)
    product_ids = subscriptions.flat_map { |subscription| subscription.items&.data || [] }.map { |item| item.price&.product }
    Integrations::Stripe::CustomerSummary.fetch_product_names(product_ids, options)
  end

  def recent_refunds(charge, time)
    # Stripe returns the first refunds of a payment. A payment with more than that is counted as over any limit.
    raise Captain::Stripe::Refused, TOO_MANY_PAYMENTS if charge.refunds.has_more

    charge.refunds.data.count { |refund| %w[failed canceled].exclude?(refund.status) && refund.created >= time.to_i }
  end

  def payment_details(charge, include_id:)
    captured_amount = charge.try(:amount_captured)
    {
      payment_id: (charge.id if include_id), status: charge.status, amount: money(charge.amount, charge.currency),
      captured_amount: money(captured_amount, charge.currency), captured: charge.try(:captured),
      refunded_amount: money(charge.amount_refunded, charge.currency), fully_refunded: charge.refunded,
      disputed: charge.disputed, created_on: date(charge.created), description: charge.description,
      failure_message: charge.failure_message
    }.compact
  end

  def invoice_details(invoice)
    {
      number: invoice.number, status: invoice.status, total: money(invoice.total, invoice.currency),
      amount_due: money(invoice.amount_due, invoice.currency),
      amount_paid: money(invoice.try(:amount_paid), invoice.currency),
      amount_remaining: money(invoice.try(:amount_remaining), invoice.currency),
      created_on: date(invoice.created), due_on: date(invoice.due_date)
    }.compact
  end

  def subscription_details(subscription, products)
    {
      status: subscription.status, cancel_at_period_end: subscription.cancel_at_period_end,
      cancels_on: date(subscription.cancel_at), canceled_on: date(subscription.canceled_at), trial_ends_on: date(subscription.trial_end),
      items: subscription.items.data.map { |item| subscription_item(item, subscription, products) },
      items_truncated: (true if subscription.items.try(:has_more) == true)
    }.compact
  end

  def subscription_item(item, subscription, products)
    price = item.price
    unit_amount = price.try(:unit_amount_decimal) || price.unit_amount
    period_end = item.try(:current_period_end) || subscription.try(:current_period_end)
    {
      plan: products[price.product] || price.nickname,
      quantity: item.quantity,
      unit_price: unit_amount && money(unit_amount, price.currency),
      billed_every: price.recurring && "#{price.recurring.interval_count} #{price.recurring.interval}",
      current_period_ends_on: date(period_end)
    }.compact
  end

  def money(amount, currency)
    Captain::Stripe::Money.format(amount, currency) unless amount.nil?
  end

  def date(timestamp)
    Time.zone.at(timestamp).to_date.iso8601 if timestamp
  end
end
