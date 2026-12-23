class Captain::RewriteService < Captain::BaseTaskService
  pattr_initialize [:account!, :content!, :operation!, { conversation_display_id: nil, private_note: false }]

  TONE_OPERATIONS = %i[casual professional friendly confident straightforward].freeze
  ALLOWED_OPERATIONS = (%i[fix_spelling_grammar improve] + TONE_OPERATIONS).freeze

  def perform
    operation_sym = operation.to_sym
    raise ArgumentError, "Invalid operation: #{operation}" unless ALLOWED_OPERATIONS.include?(operation_sym)

    send(operation_sym)
  end

  TONE_OPERATIONS.each do |tone|
    define_method(tone) do
      call_llm_with_prompt(tone_rewrite_prompt(tone.to_s))
    end
  end

  private

  def fix_spelling_grammar
    call_llm_with_prompt(prompt_from_file('fix_spelling_grammar'))
  end

  def improve
    template = prompt_from_file('improve')

    system_prompt = render_liquid_template(template, {
                                             'conversation_context' => conversation.to_llm_text(include_contact_details: true),
                                             'draft_message' => content,
                                             'formatting_rule' => Captain::ChannelFormatting.rule_for(conversation.inbox, private_note: private_note)
                                           })

    call_llm_with_prompt(system_prompt, content)
  end

  def call_llm_with_prompt(system_content, user_content = content)
    messages, placeholders = protect_urls_in_messages([
                                                        { role: 'system', content: system_content },
                                                        { role: 'user', content: user_content }
                                                      ])
    response = make_api_call(
      feature: 'editor',
      messages: messages
    )

    preserve_urls(response, placeholders)
  end

  def preserve_urls(response, placeholders)
    return response if response[:error] || placeholders.empty?

    expected_placeholders = content.scan(URL_PATTERN).map { |url| placeholders.fetch(url) }
    actual_placeholders = response[:message].to_s.scan(URL_PLACEHOLDER_PATTERN)
    message = if safe_url_placeholder_output?(response[:message], placeholders) && actual_placeholders.to_set == expected_placeholders.to_set
                restore_url_placeholders(response[:message], placeholders)
              else
                content
              end

    response_with_message(response, message)
  end

  def response_with_message(response, message)
    updated_response = response.merge(message: message)
    return updated_response unless response[:follow_up_context]

    updated_response.merge(
      follow_up_context: response[:follow_up_context].merge(original_context: content, last_response: message)
    )
  end

  def render_liquid_template(template_content, variables = {})
    Liquid::Template.parse(template_content).render(variables)
  end

  def tone_rewrite_prompt(tone)
    template = prompt_from_file('tone_rewrite')
    render_liquid_template(template, 'tone' => tone)
  end

  def event_name
    operation
  end

  def use_account_openai_hook?
    true
  end
end
