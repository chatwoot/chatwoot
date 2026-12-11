# A custom tool in a conversation where a customer is the user. A tool that needs a verified customer runs only
# for a customer who verified an email, and a verified email parameter always carries that email.
# A stored value parameter only takes a value an earlier tool of the same toolset found for that customer.
class Captain::Tools::PublicHttpTool < Captain::Tools::HttpTool
  REQUEST_PENDING = 'This request was already sent in this conversation and its result is not known yet. ' \
                    'Do not tell the customer it was done, and do not call this tool again for it. ' \
                    'Offer to hand the conversation to a support agent.'.freeze
  # Well under the message content limit, so a long response still fits in the note
  NOTE_RESULT_LIMIT = 20_000

  private

  def arguments_for(tool_context, params)
    return params unless @custom_tool.requires_verified_customer?

    conversation = find_conversation(tool_context.state)
    verified_email = Captain::ParamSources.verified_email(conversation)
    params = with_stored_values(params, tool_store(conversation, verified_email))
    # Set last, so a value from the model can never replace the verified email
    email_param = @custom_tool.verified_email_param
    email_param ? params.merge(email_param.to_sym => verified_email) : params
  end

  # Runs a guarded request at most once per conversation, tool and arguments. The marker is taken before the guards,
  # so a repeated call, for example from a second reply job, returns the first result instead of checking the rules
  # again against data the first request already changed. A refusal raises, so the request is not sent.
  def guarded_request(tool_context, arguments)
    conversation = find_conversation(tool_context.state)
    guards = tool_guards(tool_context, conversation, arguments)
    marker = Captain::ToolRequestMarker.new(guards.request_key)
    return marker.earlier_result || failure_result(REQUEST_PENDING, tool_context.state) unless marker.take

    headers = check_guards!(guards, marker, conversation)
    succeeded = false
    result = request(tool_context, arguments, headers) do |done|
      marker.finish(done)
      succeeded = true
    end
    add_result_note(conversation, result) if succeeded
    result
  end

  # Nothing was sent yet, so any error here releases the marker and a later call checks the rules again
  def check_guards!(guards, marker, conversation)
    guards.check!
    Rails.logger.info("[Captain::ToolGuards] #{@custom_tool.slug} passed for conversation #{conversation.id}, sending the request")
    guards.request_headers
  rescue StandardError
    marker.release
    raise
  end

  def tool_guards(tool_context, conversation, arguments)
    Captain::ToolGuards.new(
      @custom_tool,
      conversation: conversation, arguments: arguments,
      store: tool_store(conversation, Captain::ParamSources.verified_email(conversation)),
      fetch: ->(url) { execute_http_request(url, nil, tool_context, method: 'GET') }
    )
  end

  # Agents see what a guarded request did, even when Captain's reply is discarded or an agent took the conversation.
  # The provider already acted, so a failure here is logged and the model still gets the result.
  def add_result_note(conversation, result)
    conversation.messages.create!(
      account: conversation.account, inbox: conversation.inbox, sender: @assistant,
      message_type: :outgoing, private: true,
      content: I18n.t('captain.tool_request_note', tool: @custom_tool.title, result: result.truncate(NOTE_RESULT_LIMIT))
    )
  rescue StandardError => e
    Rails.logger.error("[Captain::ToolGuards] #{@custom_tool.slug} note failed for conversation #{conversation.id}: #{e.class} - #{e.message}")
  end

  # A blank value is filled when exactly one is stored. Any other value must be one of the stored ones.
  def with_stored_values(params, store)
    @custom_tool.stored_params.reduce(params) do |filled, param_def|
      param = param_def['name'].to_sym
      name = @custom_tool.stored_name(param_def)
      values = store.read(name)
      raise Captain::ParamSources::Unavailable, missing_value_message(name, looked_up: store.written?(name)) if values.empty?

      passed = filled[param].to_s.strip
      picked = passed.presence || (values.first if values.one?)
      raise Captain::ParamSources::Unavailable, "#{param} must be one of: #{values.join(', ')}." unless values.include?(picked)

      filled.merge(param => picked)
    end
  end

  # A lookup that found nothing is an answer. Asking for it again would repeat the same request.
  def missing_value_message(name, looked_up:)
    if looked_up
      return "The lookup found no #{name} for this customer's verified email. Do not look it up again. " \
             'Tell the customer that no record was found for that email, and ask whether they want to talk to a support agent.'
    end

    writers = @custom_tool.store_writers(name)
    next_step = writers.any? ? "Call #{writers.join(' or ')} first, then call this tool again." : 'Ask whether they want to talk to a support agent.'
    "No #{name} has been found for this customer yet. #{next_step}"
  end

  # The request already happened, so a failure here is logged and the result still goes back to the model.
  # The values are then missing, and a later tool asks the model to run this one again.
  def record_response(tool_context, params, response_body)
    return unless @custom_tool.stores_values?

    conversation = find_conversation(tool_context.state)
    verified_email = email_the_request_ran_for(conversation, params)
    return unless verified_email

    store = tool_store(conversation, verified_email)
    data = JSON.parse(response_body)
    @custom_tool.stores.each { |name, expression| store.write(name, JMESPath.search(expression, data)) }
  rescue StandardError => e
    Rails.logger.error("Captain tool store write failed for #{@custom_tool.slug}: #{e.class} - #{e.message}")
  end

  # The customer can verify another email while the request is running. The response then belongs to the earlier
  # email, so it is kept only when the email and the stored values the request used still hold for the current one.
  def email_the_request_ran_for(conversation, params)
    verified_email = Captain::ParamSources.stored_verified_email(conversation)
    return unless verified_email

    email_param = @custom_tool.verified_email_param
    return if email_param && params[email_param.to_sym] != verified_email

    store = tool_store(conversation, verified_email)
    still_stored = @custom_tool.stored_params.all? do |param_def|
      store.read(@custom_tool.stored_name(param_def)).include?(params[param_def['name'].to_sym])
    end
    verified_email if still_stored
  end

  def tool_store(conversation, verified_email)
    Captain::ToolStore.new(conversation, @custom_tool.store_namespace, verified_email)
  end
end
