require 'rails_helper'

RSpec.describe Channel::Whatsapp do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
  end
  let(:invalid_message) { I18n.t('inbox.call_recording.invalid', max: Concerns::WhatsappCallRecordingAnnouncement::PURPOSE_MAX_LENGTH) }

  def configure(settings)
    channel.provider_config = channel.provider_config.merge(settings)
  end

  it 'announces recording in English for quality and training until the inbox chooses otherwise' do
    expect(channel.call_recording_announcement).to eq(purpose: 'quality and training', announcement_language: 'en')
  end

  it 'uses the purpose and language the inbox saved' do
    configure('call_recording_purpose' => 'melhorar o atendimento', 'call_recording_announcement_language' => 'pt')

    expect(channel.call_recording_announcement).to eq(purpose: 'melhorar o atendimento', announcement_language: 'pt')
  end

  # Recording is turned off with the purpose cleared while a recorded call still rings, and that call is then answered
  it 'announces the default purpose in English even when another language is saved' do
    configure('call_recording_announcement_language' => 'hi', 'call_recording_purpose' => nil)

    expect(channel.call_recording_announcement).to eq(purpose: 'quality and training', announcement_language: 'en')
  end

  it 'accepts a purpose up to the limit Meta allows in a language Meta announces in' do
    configure('call_recording_purpose' => 'a' * Concerns::WhatsappCallRecordingAnnouncement::PURPOSE_MAX_LENGTH,
              'call_recording_announcement_language' => 'es_ES')

    expect(channel).to be_valid
  end

  it 'needs a purpose written in the announcement language when it is not English' do
    configure('call_recording_announcement_language' => 'hi')

    expect(channel).not_to be_valid
    expect(channel.errors.full_messages).to include(I18n.t('inbox.call_recording.purpose_required'))
  end

  it 'uses the English default purpose for an English variant' do
    configure('call_recording_announcement_language' => 'en_GB')

    expect(channel).to be_valid
  end

  it 'reports a language that is not text as invalid instead of failing' do
    configure('call_recording_announcement_language' => 42)

    expect(channel).not_to be_valid
    expect(channel.errors.full_messages).to eq([invalid_message])
  end

  it 'does not need a purpose while the inbox does not record calls' do
    configure('call_recording_announcement_language' => 'hi', 'recording_enabled' => false)

    expect(channel).to be_valid
  end

  {
    'a purpose over the limit' => { 'call_recording_purpose' => 'a' * (Concerns::WhatsappCallRecordingAnnouncement::PURPOSE_MAX_LENGTH + 1) },
    'a purpose that is not text' => { 'call_recording_purpose' => 42 },
    'a language Meta does not announce in' => { 'call_recording_announcement_language' => 'ja' }
  }.each do |description, settings|
    it "rejects #{description}" do
      configure(settings)

      expect(channel).not_to be_valid
      expect(channel.errors.full_messages).to include(invalid_message)
    end
  end
end
