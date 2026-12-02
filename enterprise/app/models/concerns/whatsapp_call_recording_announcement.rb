# Meta records and transcribes WhatsApp calls only after telling both participants why, in a language
# it supports. The inbox picks the purpose and language; blank values fall back to the defaults below.
# A plain module (no ActiveSupport::Concern) so it can be included into a prepended Enterprise module.
module Concerns::WhatsappCallRecordingAnnouncement
  # https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-recording#supported-announcement-languages
  ANNOUNCEMENT_LANGUAGES = %w[en en_US en_AU en_CA en_GB en_IN en_NZ nl fr de hi it kn pt es es_ES te vi].freeze
  DEFAULT_ANNOUNCEMENT_LANGUAGE = 'en'.freeze
  PURPOSE_MAX_LENGTH = 250

  def call_recording_purpose
    # Meta speaks the purpose after its own lead-in in the announcement language, so the default is English like that language
    provider_config['call_recording_purpose'].presence || I18n.t('inbox.call_recording.default_purpose', locale: :en)
  end

  def call_recording_announcement_language
    provider_config['call_recording_announcement_language'].presence || DEFAULT_ANNOUNCEMENT_LANGUAGE
  end

  def call_recording_announcement_valid
    purpose = provider_config['call_recording_purpose']
    language = provider_config['call_recording_announcement_language']
    valid_purpose = purpose.nil? || (purpose.is_a?(String) && purpose.length <= PURPOSE_MAX_LENGTH)
    valid_language = language.nil? || ANNOUNCEMENT_LANGUAGES.include?(language)
    return if valid_purpose && valid_language

    errors.add(:base, I18n.t('inbox.call_recording.invalid', max: PURPOSE_MAX_LENGTH))
  end

  # The default purpose is English, so a recorded call announced in another language needs a purpose written in it
  def call_recording_purpose_in_announcement_language
    return if provider_config['call_recording_purpose'].present? || !recording_enabled?

    language = call_recording_announcement_language
    # An unsupported value is already reported by call_recording_announcement_valid
    return if ANNOUNCEMENT_LANGUAGES.exclude?(language) || language.start_with?('en')

    errors.add(:base, I18n.t('inbox.call_recording.purpose_required'))
  end
end
