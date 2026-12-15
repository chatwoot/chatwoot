class Captain::Llm::ContactAttributesSchema < Schematist::Schema
  array :attributes, description: 'Contact attributes found in the conversation. Empty when there are none.' do
    object do
      string :attribute
      string :value
    end
  end
end
