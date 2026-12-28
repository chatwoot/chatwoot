module OauthStateSpecHelpers
  def set_oauth_state_cookie(provider, state, url = nil)
    name = "#{provider}_oauth_state"
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[name] = state
    cookies.merge("#{name}=#{Rack::Utils.escape(jar[name])}; path=/", url && URI(url))
  end

  def oauth_state_cookie(provider)
    name = "#{provider}_oauth_state"
    ActionDispatch::TestRequest.create('HTTP_COOKIE' => "#{name}=#{Rack::Utils.escape(cookies[name])}").cookie_jar.signed[name]
  end
end
