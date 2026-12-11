# Remembers one guarded request in Redis, keyed by conversation, tool and arguments. A call takes the marker before the
# rules are checked, so only one call at a time can check the rules and send. The marker holds a random token while the
# request may be running, and the formatted result once it succeeded.
class Captain::ToolRequestMarker
  KEY = 'CAPTAIN::TOOL_REQUEST::%<request_key>s'.freeze
  # Longer than the lookups and the request together at their HTTP timeouts, so a slow run keeps its marker
  PENDING_TTL = 10.minutes
  # As long as payment providers commonly keep an idempotency key
  DONE_TTL = 24.hours

  def initialize(request_key)
    @key = format(KEY, request_key: request_key)
    @pending = { state: 'pending', token: SecureRandom.hex(8) }.to_json
  end

  # True when this call took the marker. A marker released between the two reads is tried once more.
  def take
    2.times do
      return true if Redis::Alfred.set(@key, @pending, nx: true, ex: PENDING_TTL.to_i)

      @earlier = Redis::Alfred.get(@key)
      return false if @earlier
    end
    false
  end

  # The result of the earlier call, or nil while it may still be running
  def earlier_result
    JSON.parse(@earlier)['result'] if @earlier
  end

  def finish(result)
    Redis::Alfred.set(@key, { state: 'done', result: result }.to_json, ex: DONE_TTL.to_i)
  end

  # Releases only this call's own marker, so a call whose marker expired cannot release another call's
  def release
    Redis::Alfred.delete_if_equals(@key, @pending)
  end
end
