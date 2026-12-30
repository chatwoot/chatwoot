import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationHeader from '../ConversationHeader.vue';

vi.mock('vue-router', () => ({ useRoute: () => ({ params: {} }) }));

const inbox = { id: 1, channel_type: 'Channel::Email' };

const mountHeader = additionalAttributes => {
  const chat = {
    id: 1,
    inbox_id: inbox.id,
    meta: { sender: { id: 1 } },
    additional_attributes: additionalAttributes,
  };
  const store = createStore({
    getters: {
      getSelectedChat: () => chat,
      getCurrentAccountId: () => 1,
      'contacts/getContact': () => () => ({ name: 'ساناز' }),
      'inboxes/getInbox': () => () => inbox,
      'inboxes/getInboxById': () => () => inbox,
      'inboxes/getInboxes': () => [inbox],
    },
  });

  return shallowMount(ConversationHeader, {
    props: { chat },
    global: { plugins: [store] },
  });
};

describe('ConversationHeader', () => {
  it('keeps a phone number in order at the start of an RTL email subject', () => {
    const wrapper = mountHeader({ mail_subject: '021 8877 6655 تلفن' });

    expect(wrapper.text()).toContain(
      '\u2066\u202d021 8877 6655\u202c\u2069 تلفن'
    );
  });
});
