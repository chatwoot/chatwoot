import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import Message from '../Message.vue';
import ContextMenu from 'dashboard/modules/conversations/components/MessageContextMenu.vue';
import { MESSAGE_TYPES } from '../constants';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => ({})),
}));

vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({ translationContent: ref(null) }),
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: {}, query: {} }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

describe('Message', () => {
  const replyToEnabled = (messageType, inboxSupportsReplyTo) => {
    const wrapper = shallowMount(Message, {
      props: {
        id: 1,
        conversationId: 2,
        messageType,
        content: 'Nice post',
        createdAt: 1700000000,
        status: 'sent',
        inboxSupportsReplyTo,
      },
      global: { mocks: { $t: key => key } },
    });
    return wrapper.findComponent(ContextMenu).props('enabledOptions').replyTo;
  };

  const commentSupport = {
    incoming: false,
    outgoing: false,
    incomingComment: true,
  };

  it('allows replying to an incoming Instagram comment', () => {
    expect(replyToEnabled(MESSAGE_TYPES.INCOMING, commentSupport)).toBe(true);
  });

  it('does not allow replying to our own reply on a comment', () => {
    expect(replyToEnabled(MESSAGE_TYPES.OUTGOING, commentSupport)).toBe(false);
  });

  it('keeps reply-to off for inboxes without support', () => {
    const noSupport = { incoming: false, outgoing: false };

    expect(replyToEnabled(MESSAGE_TYPES.INCOMING, noSupport)).toBe(false);
  });
});
