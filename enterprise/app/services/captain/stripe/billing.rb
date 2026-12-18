# What Captain reads from Stripe for the verified customer: payments, invoices and subscriptions. Every read is made
# per customer ID found for the verified email, so a record of another customer is never returned.
class Captain::Stripe::Billing
  RECENT_LIMIT = 10

  def initialize(session)
    @session = session
  end

  def payments(include_id: true)
    recent_charges.map { |charge| payment_details(charge, include_id: include_id) }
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

  private

  def options
    @session.options
  end

  def recent_charges
    each_customer { |customer_id| ::Stripe::Charge.list({ customer: customer_id, limit: RECENT_LIMIT }, options).data }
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
