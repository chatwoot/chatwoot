class Search::ConversationCondition
  def self.build(query)
    conversations = Conversation.arel_table
    contacts = Contact.arel_table
    display_id = Arel::Nodes::Grouping.new(
      Arel::Nodes::NamedFunction.new('CAST', [conversations[:display_id].as('text')])
    )
    mail_subject = Arel::Nodes::InfixOperation.new(
      '->>',
      conversations[:additional_attributes],
      Arel::Nodes.build_quoted('mail_subject')
    )

    Search::RegexCondition.build(
      PersianSearchPattern.build(query),
      display_id,
      contacts[:name],
      contacts[:email],
      contacts[:phone_number],
      contacts[:identifier],
      mail_subject
    )
  end
end
