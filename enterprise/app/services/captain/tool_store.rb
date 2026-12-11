# Values that the tools of one toolset found for the verified customer of a conversation. Only Chatwoot writes them,
# from tool responses. Each entry records the email it was found for, so verifying another email makes it unreadable.
class Captain::ToolStore
  # Enough for a customer's own records. The values are listed to the model when it passes a wrong one.
  MAX_VALUES = 20
  # An ID is short. A longer value is not one, and it would be placed into request URLs and bodies.
  MAX_VALUE_BYTES = 255

  pattr_initialize :conversation, :namespace, :verified_email

  # A new result replaces the earlier one, so two lookups never mix the records of two customers.
  # A response can hold anything, so only text and whole numbers are kept.
  def write(name, found)
    values = Array.wrap(found).flatten.select { |value| value.is_a?(String) || value.is_a?(Integer) }.map(&:to_s)
    values = values.reject { |value| value.blank? || value.bytesize > MAX_VALUE_BYTES }.uniq.first(MAX_VALUES)
    ttl = Captain::EmailVerification.new(conversation).verified_ttl
    ::Redis::Alfred.setex(key(name), { email: verified_email, values: values }.to_json, ttl)
  end

  def read(name)
    entry(name)&.fetch('values') || []
  end

  # True once a lookup has run for this email, even when it found nothing
  def written?(name)
    entry(name).present?
  end

  private

  def entry(name)
    stored = ::Redis::Alfred.get(key(name))
    return if stored.blank?

    data = JSON.parse(stored)
    data if data['email'] == verified_email
  end

  def key(name)
    format(::Redis::RedisKeys::CAPTAIN_TOOL_STORE, conversation_id: conversation.id, namespace: namespace, name: name)
  end
end
