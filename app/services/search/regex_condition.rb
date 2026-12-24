class Search::RegexCondition
  def self.build(pattern, *columns)
    columns.map { |column| column.matches_regexp(pattern, false) }.reduce(:or)
  end
end
