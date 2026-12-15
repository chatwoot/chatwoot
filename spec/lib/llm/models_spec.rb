# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Llm::Models do
  describe '.providers' do
    it 'loads provider metadata from the config' do
      expect(described_class.providers).to include(
        'openai' => include('display_name' => 'OpenAI')
      )
    end

    it 'defines a valid probe_model for every provider' do
      described_class.providers.each do |provider, config|
        probe_model = config['probe_model']
        expect(probe_model).to be_present, "#{provider} must define a probe_model"
        expect(described_class.provider_for(probe_model)).to eq(provider)
        expect(described_class.selectable_model_for?('editor', probe_model)).to be(true), "#{probe_model} must be selectable"
      end
    end
  end

  describe '.features' do
    it 'keeps every feature default in the allowed model list' do
      described_class.features.each do |feature_key, config|
        expect(config['models']).to include(config['default']), "#{feature_key} default model must be allowed"
      end
    end

    it 'references existing models from every feature' do
      described_class.features.each do |feature_key, config|
        missing_models = config['models'].reject { |model_name| described_class.models.key?(model_name) }

        expect(missing_models).to be_empty, "#{feature_key} references missing models: #{missing_models.join(', ')}"
      end
    end

    it 'routes each FAQ operation independently' do
      expect(described_class.default_model_for('document_faq_generation')).to eq('gpt-6-luna')
      expect(described_class.default_model_for('conversation_faq_generation')).to eq('gpt-5.2')
      expect(described_class.default_model_for('conversation_faq_matching')).to eq('gpt-6-luna')
    end

    it 'offers one Copilot model setting to customers, defaulting to GPT-5.2' do
      expect(described_class.feature?('copilot')).to be(false)
      expect(described_class.default_model_for('copilot_workflows')).to eq('gpt-5.2')
      expect(described_class.features.dig('copilot_workflows', 'reasoning_effort')).to eq('none')
      expect(described_class.feature_keys).to include('copilot_workflows')
    end

    it 'offers only supported OpenAI models for conversation completion' do
      expect(described_class.models_for('conversation_completion')).to eq(
        %w[gpt-6-luna gpt-6.1-terra gpt-6-sol gpt-5.1 gpt-5.2]
      )
    end
  end

  describe '.models' do
    it 'references existing providers from every model' do
      missing_providers = described_class.models.filter_map do |model_name, config|
        provider = config['provider']
        next if described_class.providers.key?(provider)

        "#{model_name}: #{provider}"
      end

      expect(missing_providers).to be_empty
    end
  end

  describe '.feature_config' do
    it 'returns model metadata for a feature' do
      config = described_class.feature_config('editor')

      expect(config[:default]).to eq('gpt-6-luna')
      expect(config[:models].first).to include(
        id: 'gpt-6-luna',
        display_name: 'GPT-6 Luna',
        provider: 'openai',
        credit_multiplier: 1
      )
    end
  end

  describe 'model references' do
    it 'reads the provider of a config/llm.yml model from the config' do
      expect(described_class.chat_arguments('gpt-5.2')).to eq(model: 'gpt-5.2', provider: 'openai')
    end

    it 'splits a registry reference into the provider and its model ID' do
      expect(described_class.chat_arguments('anthropic:claude-haiku-5-5')).to eq(model: 'claude-haiku-5-5', provider: 'anthropic')
      expect(described_class.chat_arguments('azure:claude-haiku-5-5')).to eq(model: 'claude-haiku-5-5', provider: 'azure')
    end

    it 'keeps the colons and slashes that belong to a registry model ID' do
      expect(described_class.chat_arguments('bedrock:amazon.nova-pro-v1:0')).to eq(model: 'amazon.nova-pro-v1:0', provider: 'bedrock')
      expect(described_class.chat_arguments('openrouter:anthropic/claude-haiku-5.5'))
        .to eq(model: 'anthropic/claude-haiku-5.5', provider: 'openrouter')
    end

    it 'sends a name that is not a registry reference as given, without a provider' do
      ['custom-openai-model', 'openai/gpt-6-luna', 'mistral:7b', 'anthropic:not-a-model', 'ft:gpt-6-luna'].each do |name|
        expect(described_class.chat_arguments(name)).to eq(model: name, provider: nil)
      end
    end
  end

  describe '.selectable_model_for?' do
    it 'accepts the models config/llm.yml lists for the feature' do
      expect(described_class.selectable_model_for?('editor', 'gpt-5.1')).to be(true)
    end

    it 'accepts a registry model that takes images, calls tools, and returns structured output' do
      expect(described_class.selectable_model_for?('editor', 'anthropic:claude-haiku-5-5')).to be(true)
      expect(described_class.selectable_model_for?('editor', 'openrouter:google/gemini-4-hydrogen')).to be(true)
    end

    it 'rejects a registry model without structured output' do
      expect(described_class.selectable_model_for?('editor', 'bedrock:amazon.nova-pro-v1:0')).to be(false)
    end

    it 'rejects a registry model that is not a chat model' do
      expect(described_class.selectable_model_for?('editor', 'deepgram:nova-3-general')).to be(false)
    end

    it 'rejects names outside the registry' do
      expect(described_class.selectable_model_for?('editor', 'custom-openai-model')).to be(false)
      expect(described_class.selectable_model_for?('editor', 'anthropic:not-a-model')).to be(false)
    end

    it 'keeps the features that call OpenAI directly on their config/llm.yml models' do
      %w[pdf_faq_generation audio_transcription call_announcement help_center_search].each do |feature|
        expect(described_class.selectable_model_for?(feature, 'anthropic:claude-haiku-5-5')).to be(false)
      end
      expect(described_class.selectable_model_for?('pdf_faq_generation', 'gpt-5.2')).to be(true)
    end
  end
end
