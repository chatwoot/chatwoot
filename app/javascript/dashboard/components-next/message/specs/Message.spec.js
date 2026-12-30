import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import Avatar from 'next/avatar/Avatar.vue';
import Message from '../Message.vue';
import { MESSAGE_TYPES, SENDER_TYPES } from '../constants';

const isRTL = ref(false);

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key =>
    ({
      'accounts/isRTL': isRTL,
      'inboxes/getInbox': ref(() => ({})),
      getAutoTranslate: ref({}),
      getMessageTranslationState: ref(() => ({})),
    })[key] ?? ref(null),
}));
vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));
vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({ translationContent: ref('') }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('vue-router', () => ({ useRoute: () => ({ query: {} }) }));

const mountMessage = (messageType, type) =>
  shallowMount(Message, {
    props: {
      id: 1,
      messageType,
      content: 'سلام',
      createdAt: 1,
      status: 'sent',
      conversationId: 1,
      inboxId: 1,
      currentUserId: 1,
      senderId: 1,
      sender: { id: 1, name: 'ساناز', type },
      inboxSupportsReplyTo: { incoming: true, outgoing: true },
    },
    global: { directives: { tooltip: {} } },
  });

const agentMessage = () =>
  mountMessage(MESSAGE_TYPES.OUTGOING, SENDER_TYPES.USER);
const contactMessage = () =>
  mountMessage(MESSAGE_TYPES.INCOMING, SENDER_TYPES.CONTACT);

describe('Message', () => {
  // justify-end is the right side in LTR and the left side in RTL
  it.each([
    ['LTR', false, 'justify-end', 'justify-start'],
    ['RTL', true, 'justify-start', 'justify-end'],
  ])(
    'keeps agent messages on the right and contact messages on the left in %s',
    (_, rtl, agentClass, contactClass) => {
      isRTL.value = rtl;

      expect(agentMessage().classes()).toContain(agentClass);
      expect(contactMessage().classes()).toContain(contactClass);
    }
  );

  it.each([false, true])(
    'shows the avatar on agent messages only (RTL: %s)',
    rtl => {
      isRTL.value = rtl;

      expect(agentMessage().findComponent(Avatar).exists()).toBe(true);
      expect(contactMessage().findComponent(Avatar).exists()).toBe(false);
    }
  );
});
