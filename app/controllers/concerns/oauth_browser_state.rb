module OauthBrowserState
  STATE_COOKIE_TTL = 15.minutes

  private

  def remember_oauth_state(provider, state)
    return state if state.blank?

    cookies.signed[oauth_state_cookie_name(provider)] = {
      value: state, httponly: true, secure: request.ssl?, same_site: :lax, expires: STATE_COOKIE_TTL.from_now
    }
    state
  end

  def oauth_state_from_browser?(provider)
    browser_state = cookies.signed[oauth_state_cookie_name(provider)]
    return false unless browser_state.is_a?(String) && params[:state].is_a?(String)
    return false unless ActiveSupport::SecurityUtils.secure_compare(browser_state, params[:state])

    cookies.delete(oauth_state_cookie_name(provider))
    true
  end

  def oauth_state_cookie_name(provider)
    "#{provider}_oauth_state"
  end
end
