# Builds a case-insensitive PostgreSQL regular expression that treats
# Persian/Arabic letter variants, digit scripts and ZWNJ as interchangeable
# without losing character identity.
#
# For example, searching «یاس» compiles to
# «[یيىئ][\s‌]*[اأإآٱ][\s‌]*س», which matches «یاس» and «ياس» but not
# unrelated words; searching «۱۲۳» compiles to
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
  PERSIAN_LETTER_RANGE = /[\u0621-\u063A\u0641-\u064A\u066E-\u066F\u0671-\u06D3\u06FA-\u06FF]/
  # Stored text may contain a ZWNJ, a space or no separator at all where the
  # query omits it (for example «میشود» vs «می‌شود»).
  OPTIONAL_SEPARATOR = "[\\s\u200c]*".freeze

  def self.build(query, prefix: false)
    atoms = []
    previous_letter = false

    query.to_s.strip.each_char do |char|
      if char.match?(/\s/) || char == "\u200c"
        atoms << OPTIONAL_SEPARATOR unless atoms.last == OPTIONAL_SEPARATOR
        previous_letter = false
        next
      end

      letter = persian_letter?(char)
      atoms << OPTIONAL_SEPARATOR if letter && previous_letter
      atoms << regex_atom(char)
      previous_letter = letter
    end

    pattern = atoms.join
    prefix ? "^#{pattern}" : pattern
  end

  def self.regex_atom(char)
    return "[#{LETTER_VARIANTS[char]}]" if LETTER_VARIANTS.key?(char)

    digit_index = digit_index_for(char)
    return "[#{LATIN_DIGITS[digit_index]}#{PERSIAN_DIGITS[digit_index]}#{ARABIC_DIGITS[digit_index]}]" if digit_index

    REGEX_SPECIAL.match?(char) ? "\\#{char}" : char
  end

  def self.digit_index_for(char)
    LATIN_DIGITS.index(char) || PERSIAN_DIGITS.index(char) || ARABIC_DIGITS.index(char)
  end

  def self.persian_letter?(char)
    PERSIAN_LETTER_RANGE.match?(char)
  end

  private_class_method :regex_atom, :digit_index_for, :persian_letter?
end
