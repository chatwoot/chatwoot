require 'rails_helper'

RSpec.describe Llm::AnthropicSchema do
  let(:schema) do
    {
      type: 'object',
      properties: {
        maximum: { type: 'integer', minimum: 1, maximum: 5, description: 'Rating' },
        title: { type: 'string', maxLength: 80 },
        tags: { type: 'array', minItems: 1, maxItems: 3, items: { type: 'string', minLength: 2 } },
        steps: { type: 'array', minItems: 2, items: { type: 'string' } }
      },
      required: %w[maximum title tags steps],
      additionalProperties: false
    }
  end

  it 'moves the limits Anthropic rejects into descriptions and keeps the rest of the schema' do
    properties = described_class.from(schema).fetch('properties')

    expect(properties['maximum']).to eq('type' => 'integer', 'description' => 'Rating {minimum: 1, maximum: 5}')
    expect(properties['title']).to eq('type' => 'string', 'description' => '{maxLength: 80}')
    expect(properties['tags']).to eq(
      'type' => 'array', 'minItems' => 1, 'description' => '{maxItems: 3}', 'items' => { 'type' => 'string', 'description' => '{minLength: 2}' }
    )
    expect(properties['steps']).to eq('type' => 'array', 'description' => '{minItems: 2}', 'items' => { 'type' => 'string' })
    expect(described_class.from(schema)).to include('required' => %w[maximum title tags steps], 'additionalProperties' => false)
  end

  it 'is applied to Anthropic models only' do
    expect(Llm::Models.response_schema('anthropic:claude-haiku-5-5', Captain::ResponseSchema).to_json).not_to include('minLength":', '"minimum":')
    expect(Llm::Models.response_schema('openrouter:anthropic/claude-haiku-5.5', Captain::ResponseSchema)).to eq(Captain::ResponseSchema)
    expect(Llm::Models.response_schema('gpt-5.2', Captain::ResponseSchema)).to eq(Captain::ResponseSchema)
  end
end
