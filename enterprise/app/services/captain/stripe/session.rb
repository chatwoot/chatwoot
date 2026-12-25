# One Captain tool call against the account's Stripe connection, for the customer who verified an email in the
# conversation. Everything a tool reads or changes goes through the customers found here.
class Captain::Stripe::Session
  NOT_CONNECTED = 'Stripe is not available to you in this conversation. Do not call the Stripe tools again. ' \
                  'Ask whether the customer wants to talk to a support agent.'.freeze

  attr_reader :assistant, :conversation

  def initialize(assistant:, conversation:, tool_id: nil)
    @assistant = assistant
    @conversation = conversation
    @tool_id = tool_id
  end

  def settings
    @settings ||= Captain::Stripe::Settings.for(@assistant).tap do |settings|
      raise Captain::Stripe::Refused, NOT_CONNECTED unless settings&.enabled?
    end
  end

  def hook
    settings.hook
  end

  def connection
    @connection ||= Integrations::Stripe::Connection.new(hook)
  end

  def options
    @options ||= begin
      expected_identity = connection_identity(hook)
      token = connection.api_token
      verify_connection!(expected_identity)
      { api_key: token }
    end
  end

  # Read from stored data on every call. Raises with a message that asks the model to verify the customer first.
  def verified_email
    @verified_email ||= Captain::ParamSources.verified_email(@conversation)
  end

  def customers
    @customers ||= Captain::Stripe::CustomerResolver.new(email: verified_email, options: options).perform
  end

  def customer_ids
    customers.map(&:id)
  end

  def billing
    @billing ||= Captain::Stripe::Billing.new(self)
  end

  private

  def connection_identity(target_hook)
    [target_hook.id, target_hook.reference_id, target_hook.settings.fetch('livemode', false)]
  end

  def verify_connection!(expected_identity)
    raise Captain::Stripe::Refused, NOT_CONNECTED unless connection_identity(hook) == expected_identity

    fresh_settings = Captain::Stripe::Settings.new(hook, assistant_id: @assistant.id)
    allowed = hook.enabled? && !hook.reauthorization_required? && fresh_settings.enabled?
    allowed &&= fresh_settings.tool_enabled?(@tool_id) if @tool_id.present?
    raise Captain::Stripe::Refused, NOT_CONNECTED unless allowed
  end
end
