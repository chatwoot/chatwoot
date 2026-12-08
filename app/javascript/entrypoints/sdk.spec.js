import Cookies from 'js-cookie';
import { IFrameHelper } from '../sdk/IFrameHelper';
import './sdk';

vi.mock('../sdk/IFrameHelper', () => ({
  IFrameHelper: {
    createFrame: vi.fn(),
    sendMessage: vi.fn(),
    identify: vi.fn(),
    forgetIdentity: vi.fn(),
    markFrameReloading: vi.fn(),
    getAppFrame: vi.fn(),
    getUrl: vi.fn(),
    events: { toggleBubble: vi.fn() },
  },
}));

describe('$chatwoot.setUser', () => {
  beforeEach(() => {
    delete window.$chatwoot;
    window.chatwootSettings = {};
    vi.spyOn(Cookies, 'get').mockReturnValue(undefined);
    vi.spyOn(Cookies, 'set').mockImplementation(() => {});

    window.chatwootSDK.run({
      baseUrl: 'https://app.chatwoot.com',
      websiteToken: 'website-token',
    });
  });

  afterEach(() => {
    delete window.$chatwoot;
    delete window.chatwootSettings;
    vi.restoreAllMocks();
  });

  it('updates the SDK identity synchronously', () => {
    const user = { name: 'Pranav' };

    const result = window.$chatwoot.setUser('first-user', user);

    expect(result).toBeUndefined();
    expect(window.$chatwoot.identifier).toBe('first-user');
    expect(window.$chatwoot.user).toBe(user);
    expect(IFrameHelper.sendMessage).toHaveBeenCalledWith('set-user', {
      identifier: 'first-user',
      user,
    });
  });

  it('keeps the latest identity after consecutive calls', () => {
    const firstUser = { name: 'First user' };
    const secondUser = { name: 'Second user' };

    window.$chatwoot.setUser('first-user', firstUser);
    window.$chatwoot.setUser('second-user', secondUser);

    expect(window.$chatwoot.identifier).toBe('second-user');
    expect(window.$chatwoot.user).toBe(secondUser);
    expect(IFrameHelper.sendMessage).toHaveBeenLastCalledWith('set-user', {
      identifier: 'second-user',
      user: secondUser,
    });
  });
});

describe('$chatwoot.identify', () => {
  beforeEach(() => {
    delete window.$chatwoot;
    window.chatwootSettings = {};

    window.chatwootSDK.run({
      baseUrl: 'https://app.chatwoot.com',
      websiteToken: 'website-token',
    });
  });

  afterEach(() => {
    delete window.$chatwoot;
    delete window.chatwootSettings;
    vi.clearAllMocks();
  });

  it.each([undefined, null, '', 42, { token: 'signed-token' }])(
    'throws when the token is %j',
    identityToken => {
      expect(() => window.$chatwoot.identify(identityToken)).toThrow(
        'Identity token should be a non-empty string'
      );
      expect(IFrameHelper.identify).not.toHaveBeenCalled();
    }
  );

  it('hands the token to the widget frame', () => {
    window.$chatwoot.identify('signed-token');

    expect(IFrameHelper.identify).toHaveBeenCalledWith('signed-token');
  });
});

describe('$chatwoot.reset', () => {
  beforeEach(() => {
    delete window.$chatwoot;
    window.chatwootSettings = {};
    IFrameHelper.getAppFrame.mockReturnValue(document.createElement('iframe'));
    IFrameHelper.getUrl.mockReturnValue('https://app.chatwoot.com/widget');

    window.chatwootSDK.run({
      baseUrl: 'https://app.chatwoot.com',
      websiteToken: 'website-token',
    });
  });

  afterEach(() => {
    delete window.$chatwoot;
    delete window.chatwootSettings;
    vi.clearAllMocks();
  });

  it('forgets the identity token and waits for the reloaded frame', () => {
    window.$chatwoot.reset();

    expect(IFrameHelper.forgetIdentity).toHaveBeenCalledTimes(1);
    expect(IFrameHelper.markFrameReloading).toHaveBeenCalledTimes(1);
    expect(window.$chatwoot.resetTriggered).toBe(true);
  });
});
