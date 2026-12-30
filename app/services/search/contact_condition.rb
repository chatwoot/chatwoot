class Search::ContactCondition
  def self.build(query)
    table = Contact.arel_table
    Search::RegexCondition.build(
      PersianSearchPattern.build(query),
      table[:name],
      table[:email],
      table[:phone_number],
      table[:identifier]
    )
  end
end
