# Builds a case-insensitive PostgreSQL regular expression that treats
# Persian/Arabic letter variants, digit scripts and ZWNJ as interchangeable
# without losing character identity.
#
# For example, searching «یاس» compiles to «[یيىئ]اس», which matches «یاس»
# and «ياس» but not unrelated words; searching «۱۲۳» compiles to
# «[1۱١][2۲٢][3۳٣]», which matches Persian, Arabic or Latin digits but not
# arbitrary three-character strings.
class PersianSearchPattern
  LETTER_VARIANTS = {
    'ی' => 'یيىئ', 'ي' => 'یيىئ', 'ى' => 'یيىئ', 'ئ' => 'یيىئ',
    'ک' => 'کك', 'ك' => 'کك',
    'ه' => 'هةۀ', 'ة' => 'هةۀ', 'ۀ' => 'هةۀ',
    'ا' => 'اأإآٱ', 'أ' => 'اأإآٱ', 'إ' => 'اأإآٱ', 'آ' => 'اأإآٱ', 'ٱ' => 'اأإآٱ',
    'و' => 'وؤ', 'ؤ' => 'وؤ'
  }.freeze

  LATIN_DIGITS = '0123456789'.freeze
  PERSIAN_DIGITS = '۰۱۲۳۴۵۶۷۸۹'.freeze
  ARABIC_DIGITS = '٠١٢٣٤٥٦٧٨٩'.freeze
  REGEX_SPECIAL = /[\[\]\\^$.|?*+(){}]/

  def self.build(query, prefix: false)
    pattern = query.to_s.strip.each_char.map { |char| regex_atom(char) }.join
    prefix ? "^#{pattern}" : pattern
  end

  def self.regex_atom(char)
    return "[#{LETTER_VARIANTS[char]}]" if LETTER_VARIANTS.key?(char)

    digit_index = digit_index_for(char)
    return "[#{LATIN_DIGITS[digit_index]}#{PERSIAN_DIGITS[digit_index]}#{ARABIC_DIGITS[digit_index]}]" if digit_index

    return "[\\s\u200c]*" if char.match?(/\s/) || char == "\u200c"

    REGEX_SPECIAL.match?(char) ? "\\#{char}" : char
  end

  def self.digit_index_for(char)
    LATIN_DIGITS.index(char) || PERSIAN_DIGITS.index(char) || ARABIC_DIGITS.index(char)
  end

  private_class_method :regex_atom, :digit_index_for
end
