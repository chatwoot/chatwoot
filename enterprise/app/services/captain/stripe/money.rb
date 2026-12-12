# Stripe sends an amount in the smallest unit of its currency. This writes it the way a person reads it.
module Captain::Stripe::Money
  ZERO_DECIMAL = %w[bif clp djf gnf jpy kmf krw mga pyg rwf vnd vuv xaf xof xpf].freeze
  THREE_DECIMAL = %w[bhd jod kwd omr tnd].freeze

  def self.format(amount, currency)
    code = currency.to_s.downcase
    digits = decimal_digits(code)
    fractional_digits = amount.to_s.split('.')[1].to_s.sub(/0+\z/, '').length
    precision = digits + fractional_digits
    scaled = amount.to_d / (10**digits)
    number = precision.zero? ? scaled.to_i.to_s : Kernel.format("%.#{precision}f", scaled)
    "#{number} #{code.upcase}"
  end

  def self.decimal_digits(code)
    return 0 if ZERO_DECIMAL.include?(code)
    return 3 if THREE_DECIMAL.include?(code)

    2
  end
end
