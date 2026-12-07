require 'rails_helper'

RSpec.describe Captain::Llm::LanguageDetectionService do
  let(:account) { create(:account) }
  let(:service) { described_class.new(account: account, text: "Hi, it is on it's way!") }

  before do
    InstallationConfig.where(name: 'CAPTAIN_OPEN_AI_API_KEY').destroy_all
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'test-key')
    allow(account).to receive(:feature_enabled?).and_call_original
    allow(account).to receive(:feature_enabled?).with('captain_tasks').and_return(true)
  end

  it 'asks the model for the language code of the text and hands the response back' do
    allow(service).to receive(:make_api_call).and_return(message: { 'language' => 'en' })

    expect(service.perform).to eq(message: { 'language' => 'en' })
    expect(service.language).to eq('en')
    expect(service).to have_received(:make_api_call).with(
      hash_including(feature: 'language_detection', schema: Captain::Llm::LanguageDetectionSchema,
                     messages: array_including(hash_including(role: 'user', content: "Hi, it is on it's way!")))
    ).twice
  end

  it 'returns no language when the model cannot tell or the call fails' do
    allow(service).to receive(:make_api_call).and_return(message: { 'language' => 'und' })
    expect(service.language).to be_nil

    allow(service).to receive(:make_api_call).and_return(error: 'You are out of Copilot credits.', error_code: 429)
    expect(service.language).to be_nil
  end

  it 'does not debit Captain responses' do
    allow(service).to receive(:make_api_call).and_return(message: { 'language' => 'en' })
    allow(account).to receive(:increment_response_usage)

    service.perform

    expect(account).not_to have_received(:increment_response_usage)
  end

  it 'marks entity-only messages as non-translatable and suppresses any language' do
    allow(service).to receive(:make_api_call).and_return(
      message: {
        'verbatim_entities' => ['IKAMET SIGORTA ARACILIK HIZMETLERI LIMITED SIRKET'],
        'translatable_text' => '',
        'language' => 'tr'
      }
    )

    expect(service.detect).to eq(language: nil, translatable: false, translatable_text: '')
  end

  it 'keeps short ambiguous prose translatable even when language is und' do
    allow(service).to receive(:make_api_call).and_return(
      message: { 'verbatim_entities' => [], 'translatable_text' => 'No', 'language' => 'und' }
    )

    expect(service.detect).to eq(language: nil, translatable: true, translatable_text: 'No')
  end

  it 'includes recent conversation context when provided' do
    contextual = described_class.new(account: account, text: 'IKAMET SIGORTA', context: 'Agent: Pay 2000 TL to')
    expect(contextual).to receive(:make_api_call) do |args|
      expect(args[:messages][1][:content]).to include('Agent: Pay 2000 TL to', 'IKAMET SIGORTA')
      { message: { 'verbatim_entities' => ['IKAMET SIGORTA'], 'translatable_text' => '', 'language' => 'und' } }
    end

    contextual.detect
  end

  it 'truncates very long messages before sending them for language detection' do
    long_text = 'a' * 2500
    long_service = described_class.new(account: account, text: long_text)
    expect(long_service).to receive(:make_api_call) do |args|
      expect(args[:messages][1][:content].length).to eq(described_class::MAX_TEXT_LENGTH)
      { message: { 'verbatim_entities' => [], 'translatable_text' => 'aaa', 'language' => 'und' } }
    end

    long_service.detect
  end
end
