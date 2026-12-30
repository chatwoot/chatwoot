class Captain::Llm::MessageTranslationSchema < Schematist::Schema
  array :verbatim_spans,
        description: 'Exact spans from the message that must be copied verbatim without translating: ' \
                     'proper names, registered organization names, postal addresses, contact details, ' \
                     'account or payment identifiers, filenames, codes, product terms, and template variables such as {{contact.name}}. ' \
                     'Omit URLs here (keep URLs verbatim in translation). Empty when there are none.',
        of: :string
  string :translation,
         description: 'The message translated into the target language, keeping every span in verbatim_spans, ' \
                      'every URL, markdown, line breaks, emojis, and numbers exactly as they are.'
end
