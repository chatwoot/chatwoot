import Auth from '../api/auth';

const AUTH_HEADER_KEYS = [
  'access-token',
  'token-type',
  'client',
  'expiry',
  'uid',
];

const applyAuthHeaders = (headers, authData) => {
  AUTH_HEADER_KEYS.forEach(key => {
    headers[key] = authData[key];
  });
};

export default axios => {
  const { apiHost = '' } = window.chatwootConfig || {};
  const wootApi = axios.create({ baseURL: `${apiHost}/` });
  // Add Auth Headers to requests if logged in
  if (Auth.hasAuthCookie()) {
    applyAuthHeaders(wootApi.defaults.headers.common, Auth.getAuthData());
  }

  // A login in another tab rewrites the session cookie, but this instance keeps
  // the token it read at page load, so every request returns 401. Retry once
  // with the token now in the cookie. Other 401s (e.g. Pundit "not allowed")
  // are rejected as before: no redirect or reload here.
  const retryWithFreshToken = error => {
    const { config, response } = error;
    if (response?.status !== 401 || !config || config.authRetried) {
      return Promise.reject(error);
    }
    config.authRetried = true;

    const authData = Auth.getAuthData();
    const current = wootApi.defaults.headers.common;
    const tokenChanged =
      authData &&
      (authData['access-token'] !== current['access-token'] ||
        authData.client !== current.client);
    if (!tokenChanged) {
      return Promise.reject(error);
    }

    applyAuthHeaders(current, authData);
    applyAuthHeaders(config.headers, authData);
    return wootApi.request(config);
  };

  wootApi.interceptors.response.use(
    response => response,
    error => retryWithFreshToken(error)
  );
  return wootApi;
};
