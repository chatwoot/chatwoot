# A Captain tool that uses the account's Stripe integration. It works only for the email the customer verified with a
# one-time code in this conversation, and only on Stripe customers whose email is that one.
class Captain::Tools::StripeBaseTool < Captain::Tools::BasePublicTool
  NO_CONVERSATION = 'Stripe is not available outside a customer conversation.'.freeze
  TOOL_DISABLED = 'This Stripe tool is turned off here. Do not call it again. Offer to connect the customer with a support agent.'.freeze
  NO_CUSTOMER = 'No Stripe customer has the email this customer verified. Do not look it up again. Tell the customer no ' \
                'billing record was found for that email, and ask whether they want to talk to a support agent.'.freeze
  UNAVAILABLE = 'Stripe could not be reached just now, so nothing was read or changed. Do not guess the answer. ' \
                'Ask whether the customer wants to talk to a support agent.'.freeze

  def perform(tool_context, **params)
    conversation = find_conversation(tool_context.state)
    return failure_result(NO_CONVERSATION, tool_context.state) unless conversation

    @session = Captain::Stripe::Session.new(account: @assistant.account, conversation: conversation, tool_id: tool_id)
    return disabled_message unless @session.settings.tool_enabled?(tool_id)
    return NO_CUSTOMER if @session.customers.empty?

    log_tool_usage(self.class.name.demodulize.underscore, { conversation_id: conversation.id })
    stripe_result(@session, **params)
  rescue Captain::ParamSources::Unavailable, Captain::Stripe::Refused => e
    e.message
  rescue Integrations::Stripe::Connection::ReauthorizationRequired, ::Stripe::StripeError, OAuth2::Error, Faraday::Error => e
    log_stripe_failure(e) unless @session.connection.prompt_reauthorization_if_needed(e)
    UNAVAILABLE
  end

  private

  def tool_id
    self.class.name.demodulize.delete_suffix('Tool').underscore
  end

  def disabled_message
    TOOL_DISABLED
  end

  def stripe_result(_session, **_params)
    raise NotImplementedError
  end

  def log_stripe_failure(error)
    details = { tool: self.class.name, account_id: @assistant.account_id, error: error.class.name }
    details.merge!(code: error.code, status: error.http_status, request_id: error.request_id) if error.is_a?(::Stripe::StripeError)
    Rails.logger.error("[Captain::Stripe] #{details.compact.to_json}")
  end
end
