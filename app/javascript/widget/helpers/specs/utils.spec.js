import { IFrameHelper } from '../utils';

vi.mock('vue', () => ({
  config: {
    lang: 'el',
  },
}));

describe('#IFrameHelper', () => {
  describe('#isAValidEvent', () => {
    it('returns if the event is valid', () => {
      expect(
        IFrameHelper.isAValidEvent({
          data: 'chatwoot-widget:{"event":"config-set","locale":"fr","position":"left","hideMessageBubble":false,"showPopoutButton":true}',
          source: window.parent,
        })
      ).toEqual(true);
      expect(
        IFrameHelper.isAValidEvent({
          data: '{"event":"config-set","locale":"fr","position":"left","hideMessageBubble":false,"showPopoutButton":true}',
          source: window.parent,
        })
      ).toEqual(false);
    });

    it('returns false for events from other windows', () => {
      const otherFrame = document.createElement('iframe');
      document.body.appendChild(otherFrame);

      expect(
        IFrameHelper.isAValidEvent({
          data: 'chatwoot-widget:{"event":"set-user","identifier":"1"}',
          source: otherFrame.contentWindow,
        })
      ).toEqual(false);
      expect(
        IFrameHelper.isAValidEvent({
          data: 'chatwoot-widget:{"event":"set-user","identifier":"1"}',
          source: null,
        })
      ).toEqual(false);

      otherFrame.remove();
    });
  });
  describe('#getMessage', () => {
    it('returns parsed message', () => {
      expect(
        IFrameHelper.getMessage({
          data: 'chatwoot-widget:{"event":"config-set","locale":"fr","position":"left","hideMessageBubble":false,"showPopoutButton":true}',
        })
      ).toEqual({
        event: 'config-set',
        locale: 'fr',
        position: 'left',
        hideMessageBubble: false,
        showPopoutButton: true,
      });
    });
  });
});
