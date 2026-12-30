import './sdk';
import { IFrameHelper } from '../sdk/IFrameHelper';

describe('widget visibility while the iframe is loading', () => {
  beforeEach(() => {
    window.chatwootSDK.run({
      baseUrl: window.location.origin,
      websiteToken: 'test',
    });
  });

  afterEach(() => {
    document.body.replaceChildren();
    delete window.$chatwoot;
    vi.restoreAllMocks();
  });

  const finishLoading = () => {
    vi.spyOn(IFrameHelper, 'toggleCloseButton').mockImplementation(() => {});
    IFrameHelper.events.loaded({
      config: { authToken: 'test', channelConfig: { widgetColor: '#000000' } },
    });
  };

  it('keeps the holder hidden until the widget can handle the open request', () => {
    const holder = document.getElementById('cw-widget-holder');
    window.$chatwoot.toggle('open');
    expect(holder.classList.contains('woot--hide')).toBe(true);
    expect(window.$chatwoot.isOpen).toBe(false);

    finishLoading();
    expect(holder.classList.contains('woot--hide')).toBe(false);
    expect(window.$chatwoot.isOpen).toBe(true);
  });

  it('honors a second toggle that cancels the pending open', () => {
    window.$chatwoot.toggle();
    window.$chatwoot.toggle();
    finishLoading();
    expect(window.$chatwoot.isOpen).toBe(false);
  });
});
