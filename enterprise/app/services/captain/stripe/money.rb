# Stripe sends an amount in the smallest unit of its currency. This writes it the way a person reads it.
module Captain::Stripe::Money
  ZERO_DECIMAL = %w[bif clp djf gnf jpy kmf krw mga pyg rwf vnd vuv xaf xof xpf].freeze
  THREE_DECIMAL = %w[bhd jod kwd omr tnd].freeze

  def self.format(amount, currency)
    code = currency.to_s.downcase
    digits = decimal_digits(code)
    number = digits.zero? ? amount.to_s : Kernel.format("%.#{digits}f", amount.to_d / (10**digits))
    "#{number} #{code.upcase}"
  end

  def self.decimal_digits(code)
    return 0 if ZERO_DECIMAL.include?(code)
    return 3 if THREE_DECIMAL.include?(code)

    2
  end
end
