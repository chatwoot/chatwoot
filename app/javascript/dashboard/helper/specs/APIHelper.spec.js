import axios from 'axios';
import Auth from '../../api/auth';
import createApi from '../APIHelper';

vi.mock('../../api/auth', () => ({
  default: {
    hasAuthCookie: vi.fn(),
    getAuthData: vi.fn(),
  },
}));

const authData = token => ({
  'access-token': token,
  'token-type': 'Bearer',
  client: 'client-id',
  expiry: '1999999999',
  uid: 'agent@example.com',
});

const unauthorized = config =>
  Promise.reject(
    Object.assign(new Error('Request failed with status code 401'), {
      config,
      response: { status: 401, config },
    })
  );

describe('APIHelper', () => {
  let wootApi;
  let adapter;

  beforeEach(() => {
    Auth.hasAuthCookie.mockReturnValue(true);
    Auth.getAuthData.mockReturnValue(authData('old-token'));
    wootApi = createApi(axios);
    adapter = vi.fn(config =>
      config.headers['access-token'] === 'new-token'
        ? Promise.resolve({ data: { ok: true }, status: 200, config })
        : unauthorized(config)
    );
    wootApi.defaults.adapter = adapter;
  });

  afterEach(() => {
    vi.clearAllMocks();
  });

  it('retries a 401 once with the newer token from the cookie', async () => {
    Auth.getAuthData.mockReturnValue(authData('new-token'));

    const response = await wootApi.get('/api/v1/profile');

    expect(response.status).toBe(200);
    expect(adapter).toHaveBeenCalledTimes(2);
    expect(wootApi.defaults.headers.common['access-token']).toBe('new-token');
  });

  it('rejects a 401 without retrying when the cookie has the same token', async () => {
    await expect(wootApi.get('/api/v1/profile')).rejects.toMatchObject({
      response: { status: 401 },
    });

    expect(adapter).toHaveBeenCalledTimes(1);
  });
});
