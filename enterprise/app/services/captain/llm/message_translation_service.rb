class Captain::Llm::MessageTranslationService < Captain::BaseTaskService
  LANGUAGE_NAMES = YAML.load_file(Rails.root.join('config/languages/language_map.yml')).freeze
  # Models occasionally answer a stray "<" or "&" with a control character, which Postgres rejects in jsonb.
  CONTROL_CHARACTERS = /[\u0000-\u0008\u000B\u000C\u000E-\u001F]/

  pattr_initialize [:account!, :text!, :target_language!, { conversation_display_id: nil, context: nil }]

  # Compares only the base language, so variants of one language are never translated into each other:
  # 'pt' and 'pt_BR', but also scripts such as Simplified and Traditional Chinese ('zh-CN' and 'zh_TW').
  def self.same_language?(first, second)
    first.to_s.split(/[-_]/).first == second.to_s.split(/[-_]/).first
  end

  def perform
    response = make_api_call(feature: 'message_translation', messages: messages, schema: Captain::Llm::MessageTranslationSchema)
    return response if response[:error]

    response.merge(message: response[:message]['translation'].to_s.gsub(CONTROL_CHARACTERS, ''))
  end

  private

  def event_name
    'message_translation'
  end

  def messages
    [
      { role: 'system', content: system_prompt },
      { role: 'user', content: user_content }
    ]
  end

  def user_content
    return text if context.blank?

    <<~USER_MESSAGE
      Recent conversation context (for disambiguation only — translate only the final message):
      #{context}

      Message to translate:
      #{text}
    USER_MESSAGE
  end

  def system_prompt
    <<~SYSTEM_PROMPT_MESSAGE
      You translate a message from a customer support conversation into #{language_name}.
      First, identify all verbatim_spans in the message that must be copied unchanged: legal or company names, person names, postal or street addresses, bank details or IBANs, emails, filenames, IDs, codes, product terms, and template variables such as {{contact.name}} (omit URLs from verbatim_spans, but still keep every URL unchanged in translation).
      Do not translate words inside a legal company name or street address (for example, keep "LIMITED SIRKET", "GmbH", "Mahallesi", "Caddesi", "Rue", "Straße" as written).
      Common country names or general words used in prose outside a postal address or legal name may be translated naturally.
      Then translate only the remaining prose into #{language_name}, keeping meaning, tone, formality, markdown, line breaks, URLs, emojis, and numbers.
      Return the message unchanged when it is already written in #{language_name} or contains only verbatim spans.
    SYSTEM_PROMPT_MESSAGE
  end

  # Locales and tags share the map: 'pt-BR' and 'pt_BR' are both Portuguese (Brazil).
  def language_name
    LANGUAGE_NAMES[target_language.to_s.tr('-', '_')] || target_language
  end
end
