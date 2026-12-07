class Captain::Llm::LanguageDetectionSchema < Schematist::Schema
  array :verbatim_entities,
        description: 'Spans copied verbatim from the message that are not conversational prose and do not show the writer language: ' \
                     'legal or company names, person names, postal or street addresses, bank details or IBANs, ' \
                     'URLs, emails, filenames, IDs, and codes. Empty when there are none.',
        of: :string
  string :translatable_text,
         description: 'The remaining conversational prose after removing verbatim_entities, or empty string when nothing else remains.'
  string :language,
         description: 'BCP 47 language tag of translatable_text (like en, pt-BR or zh-TW; region or script only when shown). ' \
                      "Return 'und' when translatable_text is empty or too short or ambiguous to tell."
end
