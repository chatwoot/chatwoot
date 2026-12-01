class Captain::Llm::MessageTranslationSchema < Schematist::Schema
  string :translation, description: 'The translated message, with every URL from the original message'
end
