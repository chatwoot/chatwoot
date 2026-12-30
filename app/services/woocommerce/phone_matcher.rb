class WooCommerce::PhoneMatcher
  def self.match?(left, right)
    left_digits = digits(left)
    right_digits = digits(right)
    return false if left_digits.blank? || right_digits.blank?
    return true if left_digits == right_digits

    parsed_match?(left, right, left_digits, right_digits)
  end

  def self.parsed_match?(left, right, left_digits, right_digits)
    left_parsed = TelephoneNumber.parse(left)
    right_parsed = TelephoneNumber.parse(right)

    comparable_e164?(left_parsed, right_parsed) ||
      same_number_in_parsed_country?(left_parsed, right) ||
      same_number_in_parsed_country?(right_parsed, left) ||
      national_form_of?(left_parsed, right_digits) ||
      national_form_of?(right_parsed, left_digits)
  end
  private_class_method :parsed_match?

  def self.comparable_e164?(left_parsed, right_parsed)
    left_parsed.valid? && right_parsed.valid? && e164_digits(left_parsed) == e164_digits(right_parsed)
  end
  private_class_method :comparable_e164?

  def self.same_number_in_parsed_country?(parsed, other)
    return false unless parsed.valid? && parsed.country

    reparsed = TelephoneNumber.parse(other, parsed.country.country_id)
    reparsed.valid? && e164_digits(parsed) == e164_digits(reparsed)
  end
  private_class_method :same_number_in_parsed_country?

  def self.national_form_of?(parsed, other_digits)
    return false unless parsed.valid?

    national = parsed.normalized_number.to_s
    local = other_digits.sub(/\A0+/, '')
    national.present? && national == local
  end
  private_class_method :national_form_of?

  def self.e164_digits(parsed)
    parsed.e164_number.to_s.gsub(/\D/, '')
  end
  private_class_method :e164_digits

  def self.digits(value)
    value.to_s.gsub(/\D/, '')
  end
  private_class_method :digits
end
