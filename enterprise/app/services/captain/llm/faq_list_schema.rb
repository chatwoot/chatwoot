class Captain::Llm::FaqListSchema < Schematist::Schema
  array :faqs, description: 'Generated FAQs. Empty when the source has nothing suitable.' do
    object do
      string :question
      string :answer
    end
  end
end
