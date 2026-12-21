# Builds a case-insensitive SQL LIKE pattern that treats Persian/Arabic
# letter variants and ZWNJ as interchangeable.
#
# Stored names and messages may use Arabic yeh/kaf (ي/ك), Persian yeh/kaf
# (ی/ک), Arabic or Persian digits, or a space instead of a ZWNJ. Replacing those
# characters with the single-character LIKE wildcard lets an agent search
# «یاس» and find «ياس», or search «کامران» and find «كامران», without changing
# stored data.
class PersianSearchPattern
  VARIANT_CHARACTERS = "یيىئکكةۀأإآٱؤ۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩\u200c".freeze
  VARIANT_PATTERN = /[#{VARIANT_CHARACTERS}]/

  def self.build(query, prefix: false)
    escaped_query = ActiveRecord::Base.sanitize_sql_like(query.to_s.strip)
    pattern = escaped_query.gsub(VARIANT_PATTERN, '_')
    prefix ? "#{pattern}%" : "%#{pattern}%"
  end
end
