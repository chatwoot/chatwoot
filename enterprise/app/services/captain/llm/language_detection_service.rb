class Captain::Llm::LanguageDetectionService < Captain::BaseTaskService
  MAX_TEXT_LENGTH = 1500

  pattr_initialize [:account!, :text!, { conversation_display_id: nil, context: nil }]

  def perform
    make_api_call(feature: 'language_detection', messages: messages, schema: Captain::Llm::LanguageDetectionSchema)
  end

  def detect
    response = perform
    @failed = response[:error].present?
    Rails.logger.warn("[AutoTranslate] language detection failed: #{response[:error]}") if @failed
    build_detection(response[:message])
  end

  def language
    detect[:language]
  end

  def failed?
    @failed
  end

  private

  def build_detection(payload)
    return { language: nil, translatable: true } unless payload.is_a?(Hash)

    translatable_text = payload['translatable_text']
    has_prose = translatable_text.nil? || translatable_text.to_s.match?(/\p{L}/)
    code = payload['language']
    detected = code unless !has_prose || code.blank? || code == 'und'

    { language: detected, translatable: has_prose || truncated? }
  end

  def truncated?
    text.to_s.length > MAX_TEXT_LENGTH
  end

  def event_name
    'language_detection'
  end

  # Runs on every inbound message before anyone reads the thread, like the help center query translation:
  # a two-letter answer from a small model is not a Captain response.
  def counts_toward_usage?
    false
  end

  def messages
    [
      { role: 'system', content: system_prompt },
      { role: 'user', content: user_content }
    ]
  end

  def user_content
    sample = text.to_s[0...MAX_TEXT_LENGTH]
    return sample if context.blank?

    <<~USER_MESSAGE
      Recent conversation context (for disambiguation only — do not detect language from this):
      #{context}

      Message to analyze:
      #{sample}
    USER_MESSAGE
  end

  def system_prompt
    <<~SYSTEM_PROMPT_MESSAGE
      You identify the language a customer support message is written in.
      First, identify any non-prose verbatim_entities that do not show the writer's language: proper names, registered organization names, postal addresses, contact details, account or payment identifiers, filenames, codes, and bare field labels introducing them. Treat each full address or organization name as one indivisible entity, including descriptive words, street designations, and legal suffixes inside it. Leave verbatim_entities empty when clear conversational prose already dominates the message, and omit long URLs.
      In translatable_text, copy up to the first 10 words of remaining conversational prose after removing verbatim_entities and URLs, or an empty string if nothing else remains.
      Then return the BCP 47 tag of translatable_text only: the ISO 639-1 code such as en, de or pt, plus the region or script when the text shows it (for example pt-BR, zh-TW, zh-CN).
      Romanized prose counts as its language, so Hinglish is hi.
      When the prose mixes languages, return the language of its grammar: the language of its verbs, pronouns, articles and linking words. Nouns, terms and short phrases taken from another language do not decide it.
      Return und when translatable_text is empty or genuinely ambiguous across languages (such as "OK", "No", a number, or an emoji); return the language when a single word clearly belongs to one language (such as "Thanks", "Merci", or "Gracias").
      Informal spelling, typos and slang can make short text look like an unrelated language. Return und unless the words clearly belong to one language.
      If recent conversation context is provided, use it only to disambiguate entities or close/ambiguous words; never detect the language of the context itself.
    SYSTEM_PROMPT_MESSAGE
  end
end
