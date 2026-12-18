# The rules an admin set for refunds Captain makes. Each one is checked in code against what Stripe returns, so the
# model cannot talk its way past them. A broken rule raises, and the refund request is never sent.
class Captain::Stripe::RefundRules
  NOT_SENT = 'The refund was not sent to Stripe, so nothing changed. Do not try this payment again. Tell the customer you ' \
             'cannot make this refund here, and offer to connect them with a support agent.'.freeze
  REASONS = {
    not_paid: 'This payment did not succeed, so there is nothing to refund.',
    already_refunded: 'This payment is already fully refunded.',
    disputed: 'This payment is disputed with the bank, so it cannot be refunded here.',
    currency: 'Refunds in the currency of this payment are not allowed here.',
    amount: 'The amount is above the refund limit set for this currency.',
    age: 'The payment is older than the refund window.',
    count: 'This customer has reached the number of refunds allowed for now.'
  }.freeze

  def self.refundable_amount(charge)
    captured = charge.try(:amount_captured)
    (captured.nil? ? charge.amount : captured) - charge.amount_refunded
  end

  def initialize(limits:, charge:, billing:, now: Time.current)
    @limits = limits
    @charge = charge
    @billing = billing
    @now = now
  end

  # The amount to refund, in the smallest unit of the payment's currency
  def check!
    check_payment!
    # Read last, because it is the only rule that needs more requests to Stripe
    check_count!
    refundable_amount
  end

  # The rules that need only the payment itself
  def check_payment!
    check_payment_state!
    check_amount!
    refuse(:age) if @charge.created < (@now - @limits['max_payment_age_days'].days).to_i
  end

  # The same answer for every payment of the customer, so a list of payments checks it once
  def check_count!
    refuse(:count) if @billing.refunds_since(@now - @limits['refund_period_days'].days) >= @limits['max_refunds']
  end

  private

  def refundable_amount
    self.class.refundable_amount(@charge)
  end

  def check_payment_state!
    refuse(:not_paid) unless @charge.status == 'succeeded' && @charge.paid && @charge.try(:captured) != false
    refuse(:already_refunded) if @charge.refunded || refundable_amount <= 0
    refuse(:disputed) if @charge.disputed
  end

  # A limit is saved per currency, in that currency's smallest unit, so 5000 for USD is never read as 5000 yen
  def check_amount!
    limit = @limits['max_amounts'][@charge.currency.to_s.downcase]
    refuse(:currency) unless limit
    refuse(:amount) if refundable_amount > limit
  end

  def refuse(reason)
    raise Captain::Stripe::Refused, "#{REASONS.fetch(reason)} #{NOT_SENT}"
  end
end
