class Captain::Llm::FaqMatchSchema < Schematist::Schema
  boolean :same_faq, description: 'True only when both questions ask the same thing and both answers give the same guidance.'
end
