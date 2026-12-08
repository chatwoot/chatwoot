import { mount } from '@vue/test-utils';
import { defineComponent, h, ref } from 'vue';
import MessageList from '../MessageList.vue';
import { MESSAGE_TYPES } from '../constants';

const interceptClick = vi.fn();

vi.mock('dashboard/composables/store.js', () => ({
  useMapGetter: () => ref({}),
}));

const MessageStub = defineComponent({
  props: { id: { type: Number, required: true } },
  setup(props) {
    return () =>
      h('li', { 'data-message-id': props.id }, [
        h('a', { href: 'https://evil.example' }, 'link'),
      ]);
  },
});

const UnverifiedLinkPromptStub = defineComponent({
  setup(_props, { expose }) {
    expose({ interceptClick });
  },
  template: '<div />',
});

describe('MessageList', () => {
  const clickLinkIn = (messageType, eventName = 'click') => {
    const wrapper = mount(MessageList, {
      props: {
        currentUserId: 1,
        messages: [{ id: 7, message_type: messageType, created_at: 1 }],
      },
      global: {
        stubs: {
          Message: MessageStub,
          UnverifiedLinkPrompt: UnverifiedLinkPromptStub,
        },
      },
    });
    wrapper.find('a').trigger(eventName, { button: 1 });
  };

  beforeEach(() => {
    interceptClick.mockClear();
  });

  it('checks links in messages from the visitor', () => {
    clickLinkIn(MESSAGE_TYPES.INCOMING);
    expect(interceptClick).toHaveBeenCalled();
  });

  it('leaves links in agent messages alone', () => {
    clickLinkIn(MESSAGE_TYPES.OUTGOING);
    expect(interceptClick).not.toHaveBeenCalled();
  });
  it('checks middle clicks on links in messages from the visitor', () => {
    clickLinkIn(MESSAGE_TYPES.INCOMING, 'auxclick');
    expect(interceptClick).toHaveBeenCalled();
  });
});
