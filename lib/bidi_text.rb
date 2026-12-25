# Text direction for server-rendered pages. Keep the rules in step with
# app/javascript/shared/helpers/textDirection.js and bidiNumbers.js.
module BidiText
  RTL_TEXT = /[\p{Arabic}\p{Hebrew}\p{Syriac}\p{Thaana}\u0660-\u0669]/
  # Without the digits, which an English text can have too: "Phone:۰۲۱".
  RTL_LETTER = /(?=\p{L})#{RTL_TEXT}/
  # Persian and Urdu have letters that Arabic does not, and digits of their own.
  PERSIAN_LETTER = /[\u067e\u0686\u0698\u06a9\u06af\u06cc]/
  RTL_WORDS_THRESHOLD = 0.4
  # The beginning of a long text is enough to tell its direction.
  SAMPLE_LENGTH = 1000

  # Code, mentions, links and emails say nothing about the language of a text.
  NON_PROSE = %r{```.*?```|`[^`]*`|\[@[^\[\]]*\]\(mention:[^)]*\)|https?://\S+|www\.\S+|[^\s@]{1,64}@\S+}mi

  # Latin, Arabic (٠-٩) and Persian (۰-۹) digits.
  DIGIT = /[0-9\u0660-\u0669\u06f0-\u06f9]/
  ZERO = /[0\u0660\u06f0]/
  CARD = /#{DIGIT}{4}(?: #{DIGIT}{4}){3}/
  POSTAL_CODE = /#{DIGIT}{5}-#{DIGIT}{5}/
  # 1403-05-12, 415-555-2671. Six digits or more, so "1-2-3" is left alone.
  HYPHENATED = /(?=(?:-?#{DIGIT}){6})#{DIGIT}{1,8}(?:-#{DIGIT}{1,8}){2,4}/
  DATE_AHEAD = /(?=#{DIGIT}{4}-#{DIGIT}{1,2}-)/
  COUNTRY_CODE = /\+#{DIGIT}{1,4}(?:[ -]#{DIGIT}(?!#{DIGIT}))?/
  AREA_CODE = /#{ZERO}#{DIGIT}{0,4}/
  # (415) 555-2671. Other numbers in brackets mostly count things: "(12) 0912...".
  AREA_CODE_WITHOUT_ZERO = /#{DIGIT}{3}(?=\)[ -]?(?!#{ZERO})#{DIGIT}{3}[ -]#{DIGIT}{2})/
  PHONE_START = /
    (?:#{COUNTRY_CODE}[ -]?\(#{DIGIT}{1,5}|\((?:#{AREA_CODE}|#{AREA_CODE_WITHOUT_ZERO}))\)[ -]?|
    (?:#{COUNTRY_CODE}|#{AREA_CODE})[ -]
  /x
  PHONE_PART = /(?!#{DATE_AHEAD})#{DIGIT}{2,8}/
  # 415 555 2671, 912 345 6789
  PHONE_WITHOUT_ZERO = /#{DIGIT}{3}[ -](?!#{ZERO})#{DIGIT}{3}[ -]#{DIGIT}{4}/
  PHONE = /
    \+#{DIGIT}{7,15}|
    (?=[+(]?(?:[ ()-]{0,3}#{DIGIT}){7})(?:#{PHONE_START})
    #{PHONE_PART}(?:[ -]#{PHONE_PART}){0,4}|
    #{PHONE_WITHOUT_ZERO}
  /x
  SIGNED = %r{[+\-\u2212]#{DIGIT}+(?:[.,:/\u066b\u066c]#{DIGIT}+)*}

  # Numbers that the browser draws in the wrong order next to RTL text, e.g. "021-88776655" as "88776655-021".
  NUMBER_GROUP = %r{
    (?=[+(\-\u2212]?#{DIGIT})
    (?:(?<![\w\u0660-\u0669\u06f0-\u06f9+\-/@=&\#%])(?:#{CARD}|#{HYPHENATED}|#{POSTAL_CODE}|#{PHONE})|
    (?<![^\s(\[«"':،؛])#{SIGNED})
    (?!-?#{DIGIT}|[A-Za-z_])
  }x

  # 'rtl' when the first word is RTL or enough of the words are, nil when there are no letters or digits.
  def self.direction(text)
    text = text.to_s.first(SAMPLE_LENGTH)
    return unless text.match?(/[\p{L}\p{N}]/)

    words = words_in(text.gsub(NON_PROSE, ' ')).presence || words_in(text)
    return 'ltr' if words.empty?

    rtl_words = words.count { |word| word.match?(RTL_LETTER) }
    words.first.match?(RTL_LETTER) || rtl_words.fdiv(words.size) >= RTL_WORDS_THRESHOLD ? 'rtl' : 'ltr'
  end

  def self.rtl_text?(text)
    text.to_s.match?(RTL_TEXT)
  end

  def self.persian_digits?(text)
    text.to_s.match?(PERSIAN_LETTER) && direction(text) == 'rtl'
  end

  def self.words_in(text)
    text.split.grep(/\p{L}/)
  end
  private_class_method :words_in
end
