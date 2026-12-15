# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Llm::FeatureRouter do
  let(:account) { create(:account) }

  describe '.resolve' do
    before do
      allow(ChatwootApp).to receive(:self_hosted_paid?).and_return(false)
    end

    it 'returns the feature default without an account' do
      resolved = described_class.resolve(feature: 'editor')

      expect(resolved).to eq(
        feature: 'editor',
        provider: 'openai',
        model: 'gpt-6-luna',
        source: :default
      )
    end

    it 'uses a valid account model override' do
      account.update!(captain_models: { 'editor' => 'gpt-5.1' })

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(
        feature: 'editor',
        provider: 'openai',
        model: 'gpt-5.1',
        source: :account_override
      )
    end

    it 'uses a valid account model override for an internal feature' do
      account.update!(captain_models: { 'conversation_completion' => 'gpt-5.2' })

      resolved = described_class.resolve(feature: 'conversation_completion', account: account)

      expect(resolved).to include(
        feature: 'conversation_completion',
        provider: 'openai',
        model: 'gpt-5.2',
        source: :account_override
      )
    end

    it 'does not read the retired CAPTAIN_OPEN_AI_MODEL config' do
      allow(ChatwootApp).to receive(:self_hosted_paid?).and_return(true)
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_MODEL').update!(value: 'gpt-5.1')

      expect(described_class.resolve(feature: 'conversation_completion', account: account)).to include(model: 'gpt-6-luna', source: :default)
      expect(described_class.resolve(feature: 'copilot_workflows', account: account)).to include(model: 'gpt-5.2', source: :default)
    end

    it 'resolves GPT-5.2 as the assistant default when Captain V2 is enabled without storing an account override' do
      account.enable_features!('captain_integration')

      resolved = described_class.resolve(feature: 'assistant', account: account)

      expect(resolved).to include(
        feature: 'assistant',
        provider: 'openai',
        model: 'gpt-5.2',
        source: :default
      )
      expect(account.reload.captain_models).to be_nil
    end

    it 'keeps account model overrides ahead of the Captain V2 default' do
      account.enable_features!('captain_integration')
      account.update!(captain_models: { 'assistant' => 'gpt-5.1' })

      resolved = described_class.resolve(feature: 'assistant', account: account)

      expect(resolved).to include(
        model: 'gpt-5.1',
        source: :account_override
      )
    end

    it 'falls back to the feature default when the account override is invalid' do
      account.captain_models = { 'editor' => 'invalid-model' }

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(
        model: 'gpt-6-luna',
        source: :default
      )
    end

    it 'falls back to the feature default when the account override is blank' do
      account.update!(captain_models: { 'editor' => '' })

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(
        model: 'gpt-6-luna',
        source: :default
      )
    end

    it 'accepts a registry model as an account override' do
      account.update!(captain_models: { 'editor' => 'anthropic:claude-haiku-5-5' })

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(provider: 'anthropic', model: 'anthropic:claude-haiku-5-5', source: :account_override)
    end

    it 'reports the default an account would get without its override' do
      account.enable_features!('captain_integration')
      account.update!(captain_models: { 'assistant' => 'gpt-5.1' })

      expect(described_class.account_default(feature: 'assistant', account: account)).to include(model: 'gpt-5.2', source: :default)
    end

    context 'with installation feature defaults' do
      before do
        InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_MODELS').update!(
          value: { 'assistant' => 'gpt-6-sol', 'editor' => 'gpt-5.1' }
        )
      end

      # The config is cached in Redis, which the example's database rollback does not clear.
      after { GlobalConfig.clear_cache }

      it 'uses the installation default ahead of the feature default' do
        resolved = described_class.resolve(feature: 'editor', account: account)

        expect(resolved).to include(provider: 'openai', model: 'gpt-5.1', source: :installation_default)
      end

      it 'keeps account overrides ahead of the installation default' do
        account.update!(captain_models: { 'editor' => 'gpt-5.2' })

        resolved = described_class.resolve(feature: 'editor', account: account)

        expect(resolved).to include(model: 'gpt-5.2', source: :account_override)
      end

      it 'uses the installation default ahead of the Captain V2 assistant model' do
        account.enable_features!('captain_integration')

        resolved = described_class.resolve(feature: 'assistant', account: account)

        expect(resolved).to include(model: 'gpt-6-sol', source: :installation_default)
      end

      it 'resolves a registry model with its own provider' do
        InstallationConfig.find_by(name: 'CAPTAIN_FEATURE_MODELS').update!(value: { 'editor' => 'anthropic:claude-haiku-5-5' })

        resolved = described_class.resolve(feature: 'editor', account: account)

        expect(resolved).to include(provider: 'anthropic', model: 'anthropic:claude-haiku-5-5', source: :installation_default)
      end

      it 'ignores a saved installation default the feature no longer allows' do
        allow(GlobalConfig).to receive(:get_value).with('CAPTAIN_FEATURE_MODELS').and_return('language_detection' => 'gpt-5.2')

        resolved = described_class.resolve(feature: 'language_detection', account: account)

        expect(resolved).to include(model: 'gpt-6-luna', source: :default)
      end

      it 'leaves features without an installation default on their feature default' do
        resolved = described_class.resolve(feature: 'message_translation', account: account)

        expect(resolved).to include(model: 'gpt-6-luna', source: :default)
      end
    end

    it 'uses the feature reasoning effort when the model supports it' do
      allow(Llm::Models).to receive(:features).and_return('copilot_workflows' => { 'reasoning_effort' => 'high' })

      expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'gpt-5.2')).to eq(:high)
    end

    it 'gives another provider the feature effort when its model accepts that value' do
      expect(described_class.reasoning_effort(feature: 'document_faq_generation', model: 'anthropic:claude-haiku-5-5')).to eq(:medium)
      expect(described_class.reasoning_effort(feature: 'document_faq_generation', model: 'gemini:gemini-2.5-flash')).to be_nil
      expect(described_class.reasoning_effort(feature: 'assistant', model: 'custom-openai-model')).to be_nil
    end

    it 'turns reasoning off only for OpenAI models, even when another provider lists the none effort' do
      expect(described_class.reasoning_effort(feature: 'assistant', model: 'gpt-5.2')).to eq(:none)
      expect(described_class.reasoning_effort(feature: 'assistant', model: 'openrouter:anthropic/claude-haiku-5.5')).to be_nil
    end

    context 'with a reasoning effort set for the feature in Super Admin' do
      before do
        InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_REASONING_EFFORTS').update!(
          value: { 'assistant' => 'low', 'copilot_workflows' => 'none', 'editor' => 'high' }
        )
      end

      after { GlobalConfig.clear_cache }

      it 'uses it ahead of the config/llm.yml effort, on any provider' do
        expect(described_class.reasoning_effort(feature: 'assistant', model: 'gpt-5.2')).to eq(:low)
        expect(described_class.reasoning_effort(feature: 'assistant', model: 'anthropic:claude-haiku-5-5')).to eq(:low)
        expect(described_class.reasoning_effort(feature: 'document_faq_generation', model: 'gpt-5.2')).to eq(:medium)
      end

      it 'turns reasoning off on another provider whose model lists that level, and leaves out a level the model lacks' do
        expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'openrouter:anthropic/claude-haiku-5.5')).to eq(:none)
        expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'anthropic:claude-haiku-5-5')).to be_nil
        expect(described_class.reasoning_effort(feature: 'editor', model: 'gemini:gemini-2.5-flash')).to be_nil
      end
    end

    context 'with a reasoning effort set for the feature on the account' do
      before do
        InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_FEATURE_REASONING_EFFORTS').update!(value: { 'assistant' => 'low' })
        account.update!(captain_reasoning_efforts: { 'assistant' => 'high', 'copilot_workflows' => 'medium' })
      end

      after { GlobalConfig.clear_cache }

      it 'uses it ahead of the installation effort and the config/llm.yml effort, for that account only' do
        expect(described_class.reasoning_effort(feature: 'assistant', model: 'gpt-5.2', account: account)).to eq(:high)
        expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'gpt-5.2', account: account)).to eq(:medium)
        expect(described_class.reasoning_effort(feature: 'assistant', model: 'gpt-5.2', account: create(:account))).to eq(:low)
        expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'gpt-5.2')).to eq(:none)
      end

      it 'leaves out a level the account model does not accept' do
        expect(described_class.reasoning_effort(feature: 'assistant', model: 'gemini:gemini-2.5-flash', account: account)).to be_nil
      end
    end

    it 'does not force reasoning parameters onto custom endpoints' do
      InstallationConfig.find_or_initialize_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT').update!(value: 'https://custom.example')

      expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'gpt-5.2')).to be_nil
    end

    it 'raises for unknown features' do
      expect { described_class.resolve(feature: 'unknown_feature') }
        .to raise_error(described_class::UnknownFeatureError, 'Unknown LLM feature: unknown_feature')
    end
  end
end
