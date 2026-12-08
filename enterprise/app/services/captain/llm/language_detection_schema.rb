class Captain::Llm::LanguageDetectionSchema < Schematist::Schema
  array :verbatim_entities,
        description: 'Up to 5 brief non-prose entity spans (proper names, registered organization names, postal addresses, ' \
                     'contact details, account or payment identifiers, filenames, codes, and bare field labels introducing them) ' \
                     'that do not show the writer language. Omit long URLs and leave empty when obvious conversational prose dominates.',
        max_items: 5,
        of: :string
  string :translatable_text,
         description: 'Up to the first 10 words of remaining conversational prose after removing verbatim_entities and URLs, ' \
                      'or empty string when nothing else remains.',
         max_length: 150
  string :language,
         description: 'BCP 47 language tag of translatable_text (like en, pt-BR or zh-TW; region or script only when shown). ' \
                      "Return 'und' when translatable_text is empty or too short or ambiguous to tell."
end
