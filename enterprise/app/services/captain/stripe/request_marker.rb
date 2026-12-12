# Remembers one request that changes something in Stripe, keyed by conversation, action and the Stripe object. A call
# takes the marker before the rules are checked, so only one call at a time can check the rules and send. The marker
# holds a random token while the request may be running, and the result once it succeeded.
class Captain::Stripe::RequestMarker
  # Longer than the slowest run: paging the customer's payments, then the request with Stripe's own retries
  PENDING_TTL = 10.minutes
  # As long as Stripe keeps an idempotency key
  DONE_TTL = 24.hours

  def initialize(conversation_id:, action:, object_id:)
    @key = format(::Redis::RedisKeys::CAPTAIN_STRIPE_REQUEST, conversation_id: conversation_id, action: action, object_id: object_id)
    @pending = { state: 'pending', token: SecureRandom.hex(8) }.to_json
  end

  # True when this call took the marker. A marker released between the two reads is tried once more.
  def take
    2.times do
      return true if ::Redis::Alfred.set(@key, @pending, nx: true, ex: PENDING_TTL.to_i)

      @earlier = ::Redis::Alfred.get(@key)
      return false if @earlier
    end
    false
  end

  # True when a request for this object is running or finished, without taking the marker
  def taken?
    @earlier = ::Redis::Alfred.get(@key)
    @earlier.present?
  end

  # The result of the earlier call, or nil while it may still be running
  def earlier_result
    JSON.parse(@earlier)['result'] if @earlier
  end

  def finish(result)
    ::Redis::Alfred.set(@key, { state: 'done', result: result }.to_json, ex: DONE_TTL.to_i)
  end

  # Releases only this call's own marker, so a call whose marker expired cannot release another call's
  def release
    ::Redis::Alfred.delete_if_equals(@key, @pending)
  end
end
