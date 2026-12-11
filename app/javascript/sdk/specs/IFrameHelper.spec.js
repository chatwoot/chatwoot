import Cookies from 'js-cookie';
import { IFrameHelper } from '../IFrameHelper';
import { popoutChatWindow } from '../../widget/helpers/popoutHelper';
import { SET_USER_ERROR } from '../../widget/constants/errorTypes';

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

  describe('events.error', () => {
    it('removes the user cookie on the base domain after a set user error', () => {
      window.$chatwoot.baseDomain = '.acme.com';
      vi.spyOn(Cookies, 'remove').mockImplementation(() => {});

      IFrameHelper.events.error({ errorType: SET_USER_ERROR, data: {} });

      expect(Cookies.remove).toHaveBeenCalledWith('cw_user_website-token', {
        domain: '.acme.com',
      });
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
