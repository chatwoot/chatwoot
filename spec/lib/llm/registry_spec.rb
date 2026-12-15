require 'rails_helper'

RSpec.describe Llm::Registry do
  describe '.models' do
    it 'lists only models Captain can run, from providers in config/llm.yml' do
      references = described_class.models.map { |model| described_class.reference(model) }

      expect(references).to include('anthropic:claude-haiku-5-5', 'openrouter:google/gemini-4-hydrogen')
      expect(references).not_to include('bedrock:amazon.nova-pro-v1:0', 'deepgram:nova-3-general', 'azure:claude-haiku-5-5', 'openai:gpt-6-luna')
      expect(described_class.models.map(&:provider).uniq - Llm::Models.providers.keys).to be_empty
    end

    it 'resolves every listed model back from its reference' do
      references = described_class.models.map { |model| described_class.reference(model) }
      resolved = references.map { |reference| described_class.reference(described_class.find(reference)) }

      expect(resolved).to eq(references)
      expect(references.uniq).to eq(references)
    end
  end
end
