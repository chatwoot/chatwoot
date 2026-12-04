import Cookies from 'js-cookie';
import { IFrameHelper } from '../IFrameHelper';

describe('IFrameHelper', () => {
  const widgetOrigin = 'https://chat.example.com';
  let frame;

  const deliverAuthCookieMessage = ({ origin, source }) => {
    window.onmessage({
      origin,
      source,
      data: `chatwoot-widget:${JSON.stringify({
        event: 'setAuthCookie',
        data: { widgetAuthToken: 'conversation-token' },
      })}`,
    });
  };

  beforeEach(() => {
    window.$chatwoot = { baseUrl: widgetOrigin, websiteToken: 'website-token' };
    frame = document.createElement('iframe');
    frame.id = 'chatwoot_live_chat_widget';
    frame.src = `${widgetOrigin}/widget?website_token=website-token`;
    document.body.appendChild(frame);
    IFrameHelper.initPostMessageCommunication();
  });

  afterEach(() => {
    window.onmessage = null;
    frame.remove();
    Cookies.remove('cw_conversation');
    vi.restoreAllMocks();
  });

  describe('#initPostMessageCommunication', () => {
    it.each([
      'https://attacker.example.com',
      'https://chat.example.com.attacker.example.com',
      'null',
    ])('ignores messages from the %s origin', origin => {
      deliverAuthCookieMessage({ origin, source: frame.contentWindow });

      expect(Cookies.get('cw_conversation')).toBeUndefined();
    });

    it('ignores messages from a window other than the widget frame', () => {
      deliverAuthCookieMessage({ origin: widgetOrigin, source: window });

      expect(Cookies.get('cw_conversation')).toBeUndefined();
    });

    it('handles messages from the widget frame', () => {
      deliverAuthCookieMessage({
        origin: widgetOrigin,
        source: frame.contentWindow,
      });

      expect(Cookies.get('cw_conversation')).toBe('conversation-token');
    });
  });

  describe('#sendMessage', () => {
    it('posts messages only to the widget origin', () => {
      const postMessage = vi.spyOn(frame.contentWindow, 'postMessage');

      IFrameHelper.sendMessage('toggle-open', { isOpen: true });

      expect(postMessage).toHaveBeenCalledWith(
        'chatwoot-widget:{"event":"toggle-open","isOpen":true}',
        widgetOrigin
      );
    });
  });
});
