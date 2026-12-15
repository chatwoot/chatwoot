class Captain::Llm::ContactNotesSchema < Schematist::Schema
  array :notes, description: 'Notes about the contact. Empty when the conversation adds nothing new.' do
    string
  end
end
