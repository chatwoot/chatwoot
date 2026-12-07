class Captain::Llm::MessageTranslationSchema < Schematist::Schema
  array :verbatim_spans,
        description: 'Exact spans from the message that must be copied verbatim without translating: ' \
                     'legal or company names, person names, postal or street addresses, bank details or IBANs, ' \
                     'emails, filenames, IDs, codes, product terms, and template variables such as {{contact.name}}. ' \
                     'Omit URLs here (keep URLs verbatim in translation). Empty when there are none.',
        of: :string
  string :translation,
         description: 'The message translated into the target language, keeping every span in verbatim_spans, ' \
                      'every URL, markdown, line breaks, emojis, and numbers exactly as they are.'
end
