class WooCommerce::PhoneMatcher
  MIN_SIGNIFICANT_DIGITS = 8

  def self.match?(left, right)
    left_digits = digits(left)
    right_digits = digits(right)
    return false if left_digits.blank? || right_digits.blank?
    return true if left_digits == right_digits

    shorter, longer = [left_digits, right_digits].minmax_by(&:length)
    significant = shorter.sub(/\A0+/, '')
    significant.length >= MIN_SIGNIFICANT_DIGITS && longer.end_with?(significant)
  end

  def self.digits(value)
    value.to_s.gsub(/\D/, '')
  end
  private_class_method :digits
end
