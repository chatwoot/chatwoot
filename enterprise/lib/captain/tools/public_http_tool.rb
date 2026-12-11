# A custom tool in a conversation where a customer is the user. A tool that needs a verified customer runs only
# for a customer who verified an email, and a verified email parameter always carries that email.
# A stored value parameter only takes a value an earlier tool of the same toolset found for that customer.
class Captain::Tools::PublicHttpTool < Captain::Tools::HttpTool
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
