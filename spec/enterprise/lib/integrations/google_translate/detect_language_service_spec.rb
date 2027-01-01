require 'rails_helper'
require 'google/cloud/translate/v3'

describe Integrations::GoogleTranslate::DetectLanguageService do
  let(:account) { create(:account, settings: { auto_translate: true }) }
  let(:message) { create(:message, account: account, content: 'enable tiktok') }
  let(:hook) { create(:integrations_hook, :google_translate, account: account) }
  let(:translate_client) { double }

  before do
    account.enable_features('auto_translate', 'captain_tasks')
    account.save!
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    allow(Google::Cloud::Translate::V3::TranslationService::Client).to receive(:new).and_return(translate_client)
    allow(translate_client).to receive(:detect_language).and_return(Google::Cloud::Translate::V3::DetectLanguageResponse
      .new({ languages: [{ language_code: 'hi', confidence: 0.4 }] }))
  end

  it 'leaves the conversation language to Captain when Captain auto translate is on' do
    HookJob.perform_now(hook, 'message.created', { message: message })

    expect(translate_client).not_to have_received(:detect_language)
    expect(message.conversation.reload.additional_attributes['conversation_language']).to be_nil
  end

  it 'still detects the language when an agent turned auto translate off for the conversation' do
    message.conversation.update!(auto_translate_disabled: true)

    HookJob.perform_now(hook, 'message.created', { message: message })

    expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('hi')
  end

  it 'still detects the language when Google is the translation provider' do
    account.update!(translation_provider: 'google_translate')

    HookJob.perform_now(hook, 'message.created', { message: message })

    expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('hi')
  end
end
