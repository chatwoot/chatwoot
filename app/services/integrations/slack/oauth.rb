class Integrations::Slack::Oauth
  STATE_EXPIRY = 15.minutes

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def authorize_url(action)
    state = SecureRandom.hex(32)
    Redis::Alfred.set(state_key(state), '1', ex: STATE_EXPIRY)

    uri = URI(action)
    query = URI.decode_www_form(uri.query)
    query << ['client_id', GlobalConfigService.load('SLACK_CLIENT_ID', nil)]
    query << ['redirect_uri', Integrations::App.slack_integration_url]
    query << ['state', state]
    uri.query = URI.encode_www_form(query)
    uri.to_s
  end

  def consume_state(state)
    return false unless state.is_a?(String) && state.match?(/\A[0-9a-f]{64}\z/)

    Redis::Alfred.delete(state_key(state)) == 1
  end

  private

  def state_key(state)
    "slack:oauth:#{@account.id}:#{@user.id}:#{state}"
  end
end
