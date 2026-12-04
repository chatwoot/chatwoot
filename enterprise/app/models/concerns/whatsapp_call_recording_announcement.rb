# Meta records and transcribes WhatsApp calls only after telling both participants why, in a language
# it supports. The inbox picks the purpose and language; without a purpose it announces the English default.
# A plain module (no ActiveSupport::Concern) so it can be included into a prepended Enterprise module.
module Concerns::WhatsappCallRecordingAnnouncement
  # https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-recording#supported-announcement-languages
  ANNOUNCEMENT_LANGUAGES = %w[en en_US en_AU en_CA en_GB en_IN en_NZ nl fr de hi it kn pt es es_ES te vi].freeze
  DEFAULT_ANNOUNCEMENT_LANGUAGE = 'en'.freeze
  PURPOSE_MAX_LENGTH = 250

  # What Meta speaks before recording: its own lead-in in the language, then the purpose. The default purpose is English,
  # so without a purpose of its own the inbox announces in English, whatever language it picked.
  def call_recording_announcement
    purpose = provider_config['call_recording_purpose'].presence
    language = provider_config['call_recording_announcement_language'].presence
    return { purpose: purpose, announcement_language: language || DEFAULT_ANNOUNCEMENT_LANGUAGE } if purpose

    { purpose: I18n.t('inbox.call_recording.default_purpose', locale: :en), announcement_language: DEFAULT_ANNOUNCEMENT_LANGUAGE }
  end

  def call_recording_announcement_valid
    purpose = provider_config['call_recording_purpose']
    language = provider_config['call_recording_announcement_language']
    valid_purpose = purpose.nil? || (purpose.is_a?(String) && purpose.length <= PURPOSE_MAX_LENGTH)
    valid_language = language.nil? || ANNOUNCEMENT_LANGUAGES.include?(language)
    return if valid_purpose && valid_language

    errors.add(:base, I18n.t('inbox.call_recording.invalid', max: PURPOSE_MAX_LENGTH))
  end
end
