require 'rails_helper'

# rubocop:disable RSpec/DescribeClass
describe 'Rack::Attack auth throttles' do
  let(:ip) { '203.0.113.7' }

  def throttle_key(name, env)
    Rack::Attack.throttles.fetch(name).block.call(Rack::Attack::Request.new(env))
  end

  def build_env(path, body, content_type)
    {
      'REQUEST_METHOD' => 'POST',
      'PATH_INFO' => path,
      'SCRIPT_NAME' => '',
      'QUERY_STRING' => '',
      'CONTENT_TYPE' => content_type,
      'CONTENT_LENGTH' => body.bytesize.to_s,
      'REMOTE_ADDR' => ip,
      'rack.input' => StringIO.new(body),
      'rack.url_scheme' => 'http',
      'action_dispatch.remote_ip' => ip
    }
  end

  def json_env(body, path = '/auth/sign_in')
    build_env(path, body.to_json, 'application/json')
  end

  def form_env(params, path = '/auth/sign_in')
    build_env(path, Rack::Utils.build_nested_query(params), 'application/x-www-form-urlencoded')
  end

  describe 'login/ip' do
    it 'counts form-encoded password sign-ins by ip' do
      expect(throttle_key('login/ip', form_env({ 'email' => 'a@b.com', 'password' => 'x' }))).to eq(ip)
    end

    it 'counts JSON password sign-ins by ip' do
      expect(throttle_key('login/ip', json_env({ email: 'a@b.com', password: 'x' }))).to eq(ip)
    end

    it 'skips form-encoded verification submissions carrying mfa_token' do
      expect(throttle_key('login/ip', form_env({ 'mfa_token' => 'tok', 'otp_code' => '123456' }))).to be_nil
    end

    it 'skips JSON verification submissions carrying mfa_token' do
      expect(throttle_key('login/ip', json_env({ mfa_token: 'tok', otp_code: '123456' }))).to be_nil
    end

    it 'keys on the client ip behind a proxy, not a client-supplied Forwarded header' do
      env = form_env({ 'email' => 'a@example.com', 'password' => 'x' })
      env.merge!('REMOTE_ADDR' => '10.0.0.1', 'HTTP_X_FORWARDED_FOR' => ip, 'HTTP_FORWARDED' => 'for=198.51.100.9')
      expect(throttle_key('login/ip', env)).to eq(ip)
    end

    it 'keys on a public peer address, not a client-supplied X-Forwarded-For' do
      env = form_env({ 'email' => 'a@example.com', 'password' => 'x' })
      env['HTTP_X_FORWARDED_FOR'] = '198.51.100.9'
      env['action_dispatch.remote_ip'] = '198.51.100.9'
      expect(throttle_key('login/ip', env)).to eq(ip)
    end
  end

  describe 'api/v1/widget/conversations' do
    it 'keys on the client ip behind a proxy, not a client-supplied Forwarded header' do
      env = form_env({ 'website_token' => 'widget-token' }, '/api/v1/widget/conversations')
      env.merge!('REMOTE_ADDR' => '10.0.0.1', 'HTTP_X_FORWARDED_FOR' => ip, 'HTTP_FORWARDED' => 'for=198.51.100.9')
      expect(throttle_key('api/v1/widget/conversations', env)).to eq("#{ip}:widget-token")
    end
  end

  describe 'api/v1/widget/transcription' do
    it 'keys on the client ip behind a proxy, not a client-supplied Forwarded header' do
      env = build_env('/api/v1/widget/transcription', '', 'multipart/form-data; boundary=x')
      env.merge!('QUERY_STRING' => 'website_token=widget-token', 'REMOTE_ADDR' => '10.0.0.1',
                 'HTTP_X_FORWARDED_FOR' => ip, 'HTTP_FORWARDED' => 'for=198.51.100.9')
      expect(throttle_key('api/v1/widget/transcription', env)).to eq("widget-token:#{ip}")
    end
  end

  describe 'login/email' do
    it 'keys JSON password sign-ins by normalized email' do
      key = throttle_key('login/email', json_env({ email: ' User@Example.COM ', password: 'x' }))
      expect(key).to eq('user@example.com')
    end

    it 'keys sign-ins that pass the email via request header' do
      env = build_env('/auth/sign_in', '{"password":"x"}', 'application/json')
      env['HTTP_EMAIL'] = ' User@Example.COM '
      expect(throttle_key('login/email', env)).to eq('user@example.com')
    end

    it 'skips JSON verification submissions carrying mfa_token' do
      expect(throttle_key('login/email', json_env({ mfa_token: 'tok', otp_code: '123456' }))).to be_nil
    end

    it 'skips requests without an email instead of sharing a blank key' do
      expect(throttle_key('login/email', json_env({ otp_code: '123456' }))).to be_nil
    end

    it 'counts a non-string email under one shared key' do
      expect(throttle_key('login/email', json_env({ email: ['a@b.com'], password: 'x' }))).to eq('non-string-email')
    end

    it 'keys by the email header when the body email is false, matching the controller' do
      env = json_env({ email: false, password: 'x' })
      env['HTTP_EMAIL'] = 'User@Example.com'
      expect(throttle_key('login/email', env)).to eq('user@example.com')
    end

    it 'keys by the query string email when the body also sends one, matching the controller params' do
      env = form_env({ 'email' => ['other@example.com'], 'password' => 'x' })
      env['QUERY_STRING'] = 'email=User@Example.com'
      expect(throttle_key('login/email', env)).to eq('user@example.com')
    end

    it 'skips malformed JSON bodies without raising' do
      env = build_env('/auth/sign_in', '{"email": broken', 'application/json')
      expect(throttle_key('login/email', env)).to be_nil
    end
  end

  describe 'portal_unlock/ip' do
    it 'counts help center password attempts by ip and portal' do
      key = throttle_key('portal_unlock/ip', form_env({ 'password' => 'x' }, '/hc/docs/unlock'))

      expect(key).to eq("#{ip}:/hc/docs/unlock")
    end

    it 'counts attempts with an extension or trailing slash in the same bucket' do
      %w[/hc/docs/unlock.json /hc/docs/unlock.xml /hc/docs/unlock/].each do |path|
        expect(throttle_key('portal_unlock/ip', form_env({ 'password' => 'x' }, path))).to eq("#{ip}:/hc/docs/unlock")
      end
    end

    it 'counts attempts with a percent-encoded slug in the same bucket' do
      expect(throttle_key('portal_unlock/ip', form_env({ 'password' => 'x' }, '/hc/%64ocs/unlock'))).to eq("#{ip}:/hc/docs/unlock")
    end

    it 'keys on the client ip behind a proxy, not a client-supplied Forwarded header' do
      env = form_env({ 'password' => 'x' }, '/hc/docs/unlock')
      env.merge!('REMOTE_ADDR' => '10.0.0.1', 'HTTP_X_FORWARDED_FOR' => ip, 'HTTP_FORWARDED' => 'for=198.51.100.9')
      expect(throttle_key('portal_unlock/ip', env)).to eq("#{ip}:/hc/docs/unlock")
    end

    it 'skips other help center requests' do
      expect(throttle_key('portal_unlock/ip', form_env({ 'query' => 'x' }, '/hc/docs/en/search'))).to be_nil
    end
  end

  describe 'super_admin_login/ip' do
    it 'counts password sign-ins by ip' do
      env = form_env({ 'super_admin' => { 'email' => 'a@b.com', 'password' => 'x' } }, '/super_admin/sign_in')
      expect(throttle_key('super_admin_login/ip', env)).to eq(ip)
    end

    it 'skips code submissions' do
      env = form_env({ 'super_admin' => { 'otp_code' => '123456' } }, '/super_admin/sign_in')
      expect(throttle_key('super_admin_login/ip', env)).to be_nil
    end

    it 'counts a JSON sign-in with a null code as a password sign-in' do
      env = json_env({ super_admin: { email: 'a@b.com', password: 'x', otp_code: nil } }, '/super_admin/sign_in')
      expect(throttle_key('super_admin_login/ip', env)).to eq(ip)
    end
  end

  describe 'super_admin_mfa/ip' do
    it 'counts code submissions by ip' do
      env = form_env({ 'super_admin' => { 'otp_code' => '123456' } }, '/super_admin/sign_in')
      expect(throttle_key('super_admin_mfa/ip', env)).to eq(ip)
    end

    it 'skips password sign-ins' do
      env = form_env({ 'super_admin' => { 'email' => 'a@b.com', 'password' => 'x' } }, '/super_admin/sign_in')
      expect(throttle_key('super_admin_mfa/ip', env)).to be_nil
    end
  end

  describe 'super_admin_login/email' do
    def super_admin_env(params)
      form_env(params, '/super_admin/sign_in')
    end

    it 'keys password sign-ins by the normalized super admin email' do
      key = throttle_key('super_admin_login/email', super_admin_env({ 'super_admin' => { 'email' => ' Admin@Example.COM ', 'password' => 'x' } }))
      expect(key).to eq('admin@example.com')
    end

    it 'keys JSON password sign-ins by the normalized super admin email' do
      env = json_env({ super_admin: { email: ' Admin@Example.COM ', password: 'x' } }, '/super_admin/sign_in')
      expect(throttle_key('super_admin_login/email', env)).to eq('admin@example.com')
    end

    it 'skips malformed JSON bodies without raising' do
      env = build_env('/super_admin/sign_in', '{"super_admin": broken', 'application/json')
      expect(throttle_key('super_admin_login/email', env)).to be_nil
    end

    it 'skips code submissions instead of sharing a blank key' do
      expect(throttle_key('super_admin_login/email', super_admin_env({ 'super_admin' => { 'otp_code' => '123456' } }))).to be_nil
    end

    it 'counts a non-string super admin email under one shared key' do
      env = super_admin_env({ 'super_admin' => { 'email' => ['admin@example.com'], 'password' => 'x' } })
      expect(throttle_key('super_admin_login/email', env)).to eq('non-string-email')
    end

    it 'skips a non-hash super_admin param' do
      expect(throttle_key('super_admin_login/email', super_admin_env({ 'super_admin' => 'email' }))).to be_nil
    end
  end

  describe 'malformed query strings' do
    it 'falls back to the per-ip throttle instead of raising on an over-nested query' do
      env = build_env('/auth/sign_in', '{}', 'application/json')
      env['QUERY_STRING'] = "a#{'[b]' * 200}=x"
      expect(throttle_key('login/ip', env)).to eq(ip)
    end
  end

  describe 'mfa_login/ip' do
    it 'counts JSON verification submissions by ip' do
      expect(throttle_key('mfa_login/ip', json_env({ mfa_token: 'tok', otp_code: '123456' }))).to eq(ip)
    end
  end

  describe 'mfa_login/user' do
    let(:user) { create(:user) }
    let(:mfa_token) { Mfa::TokenService.new(user: user).generate_token }

    it 'keys verification submissions by the user the token was issued to' do
      expect(throttle_key('mfa_login/user', json_env({ mfa_token: mfa_token, otp_code: '123456' }))).to eq(user.id)
    end

    it 'shares one key across alternate encodings of the same token' do
      padded_token = "#{mfa_token}=="
      expect(Mfa::TokenService.new(token: padded_token).verify_token).to eq(user)

      expect(throttle_key('mfa_login/user', form_env({ 'mfa_token' => padded_token, 'otp_code' => '123456' }))).to eq(user.id)
    end

    it 'skips tokens that do not verify' do
      expect(throttle_key('mfa_login/user', json_env({ mfa_token: 'tok', otp_code: '123456' }))).to be_nil
    end

    it 'skips expired tokens' do
      token = mfa_token
      travel_to(Mfa::TokenService::MFA_TOKEN_EXPIRY.from_now + 1.minute) do
        expect(throttle_key('mfa_login/user', json_env({ mfa_token: token, otp_code: '123456' }))).to be_nil
      end
    end

    it 'keys by the query string token when the body also sends one, matching the controller params' do
      env = form_env({ 'mfa_token' => 'body-token', 'otp_code' => '123456' })
      env['QUERY_STRING'] = "mfa_token=#{mfa_token}"
      expect(throttle_key('mfa_login/user', env)).to eq(user.id)
    end

    it 'keys by the query string token when the body sends an array' do
      env = form_env({ 'mfa_token' => ['other-token'], 'otp_code' => '123456' })
      env['QUERY_STRING'] = "mfa_token=#{mfa_token}"
      expect(throttle_key('mfa_login/user', env)).to eq(user.id)
    end

    it 'skips tokens issued for a different purpose' do
      setup_token = Mfa::SetupTokenService.new(user: user).generate_token
      expect(throttle_key('mfa_login/user', json_env({ mfa_token: setup_token, otp_code: '123456' }))).to be_nil
    end
  end

  describe 'mfa_login/token' do
    let(:user) { create(:user) }

    it 'keys other sign-in tokens by the raw token' do
      setup_token = Mfa::SetupTokenService.new(user: user).generate_token
      expect(throttle_key('mfa_login/token', json_env({ mfa_token: setup_token, otp_code: '123456' }))).to eq(setup_token)
    end

    it 'leaves MFA login tokens to the per-user throttle' do
      mfa_token = Mfa::TokenService.new(user: user).generate_token
      expect(throttle_key('mfa_login/token', json_env({ mfa_token: mfa_token, otp_code: '123456' }))).to be_nil
    end
  end

  describe 'reset_password/email' do
    it 'keys JSON requests by normalized email' do
      key = throttle_key('reset_password/email', json_env({ email: ' User@Example.COM ' }, '/auth/password'))
      expect(key).to eq('user@example.com')
    end

    it 'skips requests without an email instead of sharing a blank key' do
      expect(throttle_key('reset_password/email', json_env({ redirect_url: '/' }, '/auth/password'))).to be_nil
    end

    it 'ignores the email header, which this endpoint does not honor' do
      env = build_env('/auth/password', '{}', 'application/json')
      env['HTTP_EMAIL'] = 'victim@example.com'
      expect(throttle_key('reset_password/email', env)).to be_nil
    end
  end

  describe 'resend_confirmation/email' do
    it 'skips requests without an email instead of sharing a blank key' do
      expect(throttle_key('resend_confirmation/email', json_env({}, '/resend_confirmation'))).to be_nil
    end
  end

  describe 'API user throttles' do
    let(:env) { Rack::MockRequest.env_for('/api/v2/accounts/1/reports', 'REMOTE_ADDR' => ip) }

    it 'shares the reports key for legacy and bearer API tokens' do
      name = '/api/v2/accounts/:account_id/reports/user'
      expect(throttle_key(name, env.merge('HTTP_API_ACCESS_TOKEN' => 'api-token'))).to eq('api-token:1')
      expect(throttle_key(name, env.merge('HTTP_AUTHORIZATION' => 'bearer   api-token'))).to eq('api-token:1')
    end

    it 'keys reports drilldown by the bearer API token' do
      env = Rack::MockRequest.env_for('/api/v2/accounts/1/reports/drilldown', 'HTTP_AUTHORIZATION' => 'Bearer api-token')
      expect(throttle_key('/api/v2/accounts/:account_id/reports/drilldown/user', env)).to eq('api-token:1')
    end

    it 'keys conversation meta by the bearer API token' do
      env = Rack::MockRequest.env_for('/api/v1/accounts/1/conversations/meta', 'HTTP_AUTHORIZATION' => 'Bearer api-token')
      expect(throttle_key('/api/v1/accounts/:account_id/conversations/meta/user', env)).to eq('api-token:1')
    end

    it 'keys the conversation list by the bearer API token' do
      env = Rack::MockRequest.env_for('/api/v1/accounts/1/conversations?page=2', 'HTTP_AUTHORIZATION' => 'Bearer api-token')
      expect(throttle_key('/api/v1/accounts/:account_id/conversations/user', env)).to eq('api-token:1')
    end

    it 'keeps other conversation routes and conversation creation out of the list throttle' do
      name = '/api/v1/accounts/:account_id/conversations/user'
      headers = { 'HTTP_AUTHORIZATION' => 'Bearer api-token' }
      %w[/api/v1/accounts/1/conversations/meta /api/v1/accounts/1/conversations/5 /api/v1/accounts/1/contacts/5/conversations].each do |path|
        expect(throttle_key(name, Rack::MockRequest.env_for(path, headers))).to be_nil
      end
      expect(throttle_key(name, Rack::MockRequest.env_for('/api/v1/accounts/1/conversations', headers.merge(method: 'POST')))).to be_nil
    end

    it 'keys the conversation filter by the bearer API token' do
      env = Rack::MockRequest.env_for('/api/v1/accounts/1/conversations/filter?page=2', 'HTTP_AUTHORIZATION' => 'Bearer api-token', :method => 'POST')
      expect(throttle_key('/api/v1/accounts/:account_id/conversations/filter/user', env)).to eq('api-token:1')
    end

    it 'keeps other filter routes and non-POST requests out of the conversation filter throttle' do
      name = '/api/v1/accounts/:account_id/conversations/filter/user'
      headers = { 'HTTP_AUTHORIZATION' => 'Bearer api-token', :method => 'POST' }
      %w[/api/v1/accounts/1/contacts/filter /api/v1/accounts/1/conversations /api/v1/accounts/1/conversations/5].each do |path|
        expect(throttle_key(name, Rack::MockRequest.env_for(path, headers))).to be_nil
      end
      expect(throttle_key(name, Rack::MockRequest.env_for('/api/v1/accounts/1/conversations/filter', headers.merge(method: 'GET')))).to be_nil
    end

    it 'gives the bearer token precedence over other identity headers' do
      headers = { 'HTTP_AUTHORIZATION' => 'Bearer api-token', 'HTTP_UID' => 'other-user', 'HTTP_API_ACCESS_TOKEN' => 'other-token' }
      expect(throttle_key('/api/v2/accounts/:account_id/reports/user', env.merge(headers))).to eq('api-token:1')
    end

    it 'preserves dashboard UID keys with and without encoded bearer credentials' do
      credentials = { uid: 'user@example.com', client: 'client', 'access-token': 'session-token' }
      encoded = Base64.strict_encode64(credentials.to_json)
      name = '/api/v2/accounts/:account_id/reports/user'
      expect(throttle_key(name, env.merge('HTTP_UID' => credentials[:uid]))).to eq('user@example.com:1')
      expect(throttle_key(name, env.merge('HTTP_AUTHORIZATION' => "Bearer #{encoded}"))).to eq('user@example.com:1')
      expect(throttle_key(name, env.merge('HTTP_AUTHORIZATION' => "Bearer junk #{encoded}"))).to eq('user@example.com:1')
    end

    it 'skips missing and empty credentials' do
      name = '/api/v2/accounts/:account_id/reports/user'
      expect(throttle_key(name, env)).to be_nil
      expect(throttle_key(name, env.merge('HTTP_AUTHORIZATION' => 'Bearer', 'HTTP_API_ACCESS_TOKEN' => 'api-token'))).to be_nil
    end
  end

  describe 'throttle event logging' do
    it 'masks bearer tokens even when a UID header is supplied' do
      env = Rack::MockRequest.env_for('/api/v2/accounts/1/reports',
                                      'HTTP_AUTHORIZATION' => 'Bearer api-token-secret', 'HTTP_UID' => 'spoofed-user')
      request = Rack::Attack::Request.new(env)

      expect(Rails.logger).to receive(:warn).with(a_string_including('user_identifier: "api-t...[REDACTED]"'))
      ActiveSupport::Notifications.instrument('throttle.rack_attack', request: request)
    end

    it 'logs the dashboard UID for encoded bearer credentials' do
      credentials = { uid: 'user@example.com', client: 'client', 'access-token': 'session-token' }
      env = Rack::MockRequest.env_for('/api/v2/accounts/1/reports',
                                      'HTTP_AUTHORIZATION' => "Bearer #{Base64.strict_encode64(credentials.to_json)}")
      request = Rack::Attack::Request.new(env)

      expect(Rails.logger).to receive(:warn).with(a_string_including('user_identifier: "user@example.com"'))
      ActiveSupport::Notifications.instrument('throttle.rack_attack', request: request)
    end

    it 'logs which rule matched' do
      env = form_env({ 'email' => 'a@b.com', 'password' => 'x' })
      env['rack.attack.matched'] = 'login/ip'
      request = Rack::Attack::Request.new(env)

      expect(Rails.logger).to receive(:warn).with(a_string_including('matched_rule: "login/ip"'))
      ActiveSupport::Notifications.instrument('throttle.rack_attack', request: request)
    end
  end
end

# rubocop:enable RSpec/DescribeClass
