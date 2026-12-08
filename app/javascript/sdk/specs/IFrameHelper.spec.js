import Cookies from 'js-cookie';
import { IFrameHelper } from '../IFrameHelper';
import { fnv1a128 } from '../cookieHelpers';
import { popoutChatWindow } from '../../widget/helpers/popoutHelper';

vi.mock('../../widget/helpers/popoutHelper', () => ({
  popoutChatWindow: vi.fn(),
}));

const buildMessage = payload => `chatwoot-widget:${JSON.stringify(payload)}`;

describe('IFrameHelper', () => {
  let iframe;
  let otherFrame;

  const postFrom = (source, payload) => {
    window.onmessage({ data: buildMessage(payload), source });
  };

  beforeEach(() => {
    iframe = document.createElement('iframe');
    iframe.id = 'chatwoot_live_chat_widget';
    otherFrame = document.createElement('iframe');
    document.body.appendChild(iframe);
    document.body.appendChild(otherFrame);

    window.$chatwoot = {
      baseUrl: 'https://app.chatwoot.com',
      websiteToken: 'website-token',
      toggle: vi.fn(),
    };
    IFrameHelper.initPostMessageCommunication();
  });

  afterEach(() => {
    iframe.remove();
    otherFrame.remove();
    window.onmessage = null;
    delete window.$chatwoot;
    vi.restoreAllMocks();
    popoutChatWindow.mockClear();
  });

  describe('#initPostMessageCommunication', () => {
    it('handles events sent by the widget frame', () => {
      const closeChat = vi
        .spyOn(IFrameHelper.events, 'closeChat')
        .mockImplementation(() => {});

      postFrom(iframe.contentWindow, { event: 'closeChat' });

      expect(closeChat).toHaveBeenCalledTimes(1);
    });

    it('ignores events sent by other frames', () => {
      const closeChat = vi
        .spyOn(IFrameHelper.events, 'closeChat')
        .mockImplementation(() => {});

      postFrom(otherFrame.contentWindow, { event: 'closeChat' });

      expect(closeChat).not.toHaveBeenCalled();
    });

    it('ignores events sent by the host window', () => {
      const setAuthCookie = vi
        .spyOn(IFrameHelper.events, 'setAuthCookie')
        .mockImplementation(() => {});

      postFrom(window, {
        event: 'setAuthCookie',
        data: { widgetAuthToken: 'other-token' },
      });

      expect(setAuthCookie).not.toHaveBeenCalled();
    });

    it('ignores events without a source', () => {
      const closeChat = vi
        .spyOn(IFrameHelper.events, 'closeChat')
        .mockImplementation(() => {});

      postFrom(null, { event: 'closeChat' });

      expect(closeChat).not.toHaveBeenCalled();
    });

    it('ignores events when the widget frame is missing', () => {
      const closeChat = vi
        .spyOn(IFrameHelper.events, 'closeChat')
        .mockImplementation(() => {});
      const frameWindow = iframe.contentWindow;
      iframe.remove();

      postFrom(frameWindow, { event: 'closeChat' });

      expect(closeChat).not.toHaveBeenCalled();
    });
  });

  describe('#identify', () => {
    const IDENTIFY_COOKIE = 'cw_identify_website-token';
    const SESSION_TOKEN = 'session-token';
    const FIRST_TOKEN = 'header.first-claims.signature';
    const SECOND_TOKEN = 'header.second-claims.signature';

    const loadWidget = (authToken = SESSION_TOKEN) => {
      IFrameHelper.events.loaded({
        config: { authToken, channelConfig: { widgetColor: '#1f93ff' } },
      });
    };

    const identifyCalls = () =>
      IFrameHelper.sendMessage.mock.calls.filter(
        ([event]) => event === 'identify'
      );

    beforeEach(() => {
      vi.spyOn(IFrameHelper, 'sendMessage').mockImplementation(() => {});
      vi.spyOn(IFrameHelper, 'onLoad').mockImplementation(() => {});
      vi.spyOn(IFrameHelper, 'toggleCloseButton').mockImplementation(() => {});
      window.$chatwoot.hasLoaded = false;
      Cookies.set('cw_conversation', SESSION_TOKEN);
    });

    afterEach(() => {
      IFrameHelper.forgetIdentity();
      Cookies.remove('cw_conversation');
      Cookies.remove('cw_user_website-token');
    });

    it('sends the token and stores only its hash after the widget loads', () => {
      loadWidget();

      IFrameHelper.identify(FIRST_TOKEN);

      expect(identifyCalls()).toEqual([
        ['identify', { identityToken: FIRST_TOKEN }],
      ]);
      expect(Cookies.get(IDENTIFY_COOKIE)).toBe(fnv1a128(FIRST_TOKEN));
      expect(document.cookie).not.toContain(FIRST_TOKEN);
    });

    it('skips a repeated call with the same token', () => {
      loadWidget();

      IFrameHelper.identify(FIRST_TOKEN);
      IFrameHelper.identify(FIRST_TOKEN);

      expect(identifyCalls()).toHaveLength(1);
    });

    it('skips the token sent on an earlier page load of the same session', () => {
      Cookies.set(IDENTIFY_COOKIE, fnv1a128(FIRST_TOKEN));
      loadWidget();

      IFrameHelper.identify(FIRST_TOKEN);

      expect(identifyCalls()).toEqual([]);
    });

    it('sends a new token', () => {
      loadWidget();

      IFrameHelper.identify(FIRST_TOKEN);
      IFrameHelper.identify(SECOND_TOKEN);

      expect(identifyCalls()).toEqual([
        ['identify', { identityToken: FIRST_TOKEN }],
        ['identify', { identityToken: SECOND_TOKEN }],
      ]);
      expect(Cookies.get(IDENTIFY_COOKIE)).toBe(fnv1a128(SECOND_TOKEN));
    });

    it('keeps a call made before load and sends it once when the widget loads', () => {
      IFrameHelper.identify(FIRST_TOKEN);
      IFrameHelper.identify(FIRST_TOKEN);

      expect(identifyCalls()).toEqual([]);
      expect(Cookies.get(IDENTIFY_COOKIE)).toBeUndefined();

      loadWidget();
      IFrameHelper.identify(FIRST_TOKEN);

      expect(identifyCalls()).toEqual([
        ['identify', { identityToken: FIRST_TOKEN }],
      ]);
      expect(Cookies.get(IDENTIFY_COOKIE)).toBe(fnv1a128(FIRST_TOKEN));
    });

    it('sends only the latest token given before load', () => {
      IFrameHelper.identify(FIRST_TOKEN);
      IFrameHelper.identify(SECOND_TOKEN);

      loadWidget();

      expect(identifyCalls()).toEqual([
        ['identify', { identityToken: SECOND_TOKEN }],
      ]);
    });

    it('sends the token again when the session cookie is gone', () => {
      Cookies.set(IDENTIFY_COOKIE, fnv1a128(FIRST_TOKEN));
      Cookies.remove('cw_conversation');

      IFrameHelper.identify(FIRST_TOKEN);
      loadWidget('new-session-token');

      expect(identifyCalls()).toEqual([
        ['identify', { identityToken: FIRST_TOKEN }],
      ]);
    });

    it('sends the token again when the widget replaces the session', () => {
      Cookies.set(IDENTIFY_COOKIE, fnv1a128(FIRST_TOKEN));

      loadWidget('replacement-session-token');
      IFrameHelper.identify(FIRST_TOKEN);

      expect(identifyCalls()).toEqual([
        ['identify', { identityToken: FIRST_TOKEN }],
      ]);
    });

    it('removes the hash when the widget reports an identify error', () => {
      const onError = vi.fn();
      window.addEventListener('chatwoot:error', onError);
      Cookies.set('cw_user_website-token', 'user-hash');
      loadWidget();
      IFrameHelper.identify(FIRST_TOKEN);

      IFrameHelper.events.error({
        errorType: 'IDENTIFY_ERROR',
        data: { error: 'Invalid identity token' },
      });
      IFrameHelper.identify(FIRST_TOKEN);

      window.removeEventListener('chatwoot:error', onError);
      expect(onError.mock.calls[0][0].detail).toEqual({
        error: 'Invalid identity token',
      });
      expect(identifyCalls()).toHaveLength(2);
      expect(Cookies.get('cw_user_website-token')).toBe('user-hash');
    });

    it('keeps the hash when the widget reports a set user error', () => {
      loadWidget();
      IFrameHelper.identify(FIRST_TOKEN);

      IFrameHelper.events.error({ errorType: 'SET_USER_ERROR', data: {} });

      expect(Cookies.get(IDENTIFY_COOKIE)).toBe(fnv1a128(FIRST_TOKEN));
    });

    it('forgets the waiting token and the hash', () => {
      Cookies.set(IDENTIFY_COOKIE, fnv1a128(FIRST_TOKEN));
      IFrameHelper.identify(SECOND_TOKEN);

      IFrameHelper.forgetIdentity();
      loadWidget();

      expect(identifyCalls()).toEqual([]);
      expect(Cookies.get(IDENTIFY_COOKIE)).toBeUndefined();
    });
  });

  describe('events.popoutChatWindow', () => {
    it('opens the popout using the SDK configuration', () => {
      vi.spyOn(Cookies, 'get').mockReturnValue('conversation-token');

      postFrom(iframe.contentWindow, {
        event: 'popoutChatWindow',
        baseUrl: 'https://example.com',
        websiteToken: 'other-token',
        locale: 'fr',
      });

      expect(window.$chatwoot.toggle).toHaveBeenCalledWith('close');
      expect(popoutChatWindow).toHaveBeenCalledWith(
        'https://app.chatwoot.com',
        'website-token',
        'fr',
        'conversation-token'
      );
    });
  });
});
