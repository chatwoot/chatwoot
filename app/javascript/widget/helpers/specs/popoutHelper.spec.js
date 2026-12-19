import { popoutChatWindow } from '../popoutHelper';

describe('#popoutChatWindow', () => {
  let openSpy;

  beforeEach(() => {
    openSpy = vi.spyOn(window, 'open').mockReturnValue({ focus: vi.fn() });
    vi.spyOn(console, 'log').mockImplementation(() => {});
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('opens the widget in a new window', () => {
    popoutChatWindow(
      'https://app.chatwoot.com',
      'website-token',
      'en',
      'conversation-token'
    );

    expect(openSpy).toHaveBeenCalledWith(
      'https://app.chatwoot.com/widget?cw_conversation=conversation-token&website_token=website-token&locale=en',
      'webwidget_session_website-token',
      'resizable=off,width=400,height=600'
    );
  });

  it('does not open a window for a non-http origin', () => {
    popoutChatWindow(
      // eslint-disable-next-line no-script-url
      'javascript://x/base',
      'website-token',
      'en',
      'conversation-token'
    );

    expect(openSpy).not.toHaveBeenCalled();
  });
});
