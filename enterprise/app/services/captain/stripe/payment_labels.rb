# The text that names a payment to the customer on a refund button or a line of the refund list: amount, date paid and
# description. Payments that would read the same also get the time of day, and then the seconds, so the customer can
# tell them apart. The date and the time are in UTC and the time says so, because the customer's time zone is not known.
class Captain::Stripe::PaymentLabels
  MAX_DESCRIPTION_LENGTH = 80
  TIME_FORMATS = ['%H:%M', '%H:%M:%S'].freeze

  def initialize(locale)
    @locale = locale
  end

  def for(charges)
    details(charges).pluck(:title)
  end

  def details(charges)
    details = charges.map { |charge| detail(charge) }
    TIME_FORMATS.each do |time_format|
      repeated = details.tally.select { |_detail, count| count > 1 }.keys
      break if repeated.empty?

      details = charges.zip(details).map { |charge, detail| repeated.include?(detail) ? detail(charge, time_format) : detail }
    end
    details
  end

  private

  def detail(charge, time_format = nil)
    paid_at = Time.at(charge.created).utc
    date = I18n.l(paid_at.to_date, format: :long, locale: @locale)
    date = t('date_with_time', date: date, time: paid_at.strftime(time_format)) if time_format
    amount = Captain::Stripe::Money.format(Captain::Stripe::RefundRules.refundable_amount(charge), charge.currency)
    parts = { amount: amount, date: date, description: charge.description.to_s.squish.truncate(MAX_DESCRIPTION_LENGTH) }
    title = parts[:description].blank? ? t('payment', **parts.except(:description)) : t('payment_with_description', **parts)
    parts.merge(title: title)
  end

  def t(key, **)
    I18n.t("captain.stripe.refund_prompt.#{key}", locale: @locale, **)
  end
end
