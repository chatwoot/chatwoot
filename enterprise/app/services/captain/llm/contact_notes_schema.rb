class Captain::Llm::ContactNotesSchema < Schematist::Schema
  array :notes, max_items: 50, description: 'Notes about the contact. Empty when the conversation adds nothing new.' do
    string
  end
end
