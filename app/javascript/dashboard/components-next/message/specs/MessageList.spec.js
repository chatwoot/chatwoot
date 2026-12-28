import { mount } from '@vue/test-utils';
import { defineComponent, h, ref } from 'vue';
import MessageList from '../MessageList.vue';
import { MESSAGE_TYPES } from '../constants';

const interceptClick = vi.fn();

vi.mock('dashboard/composables/store.js', () => ({
  useMapGetter: () => ref({}),
}));

const MessageStub = defineComponent({
  props: {
    id: { type: Number, required: true },
    inReplyTo: { type: Object, default: null },
    groupWithNext: { type: Boolean, default: false },
  },
  setup(props) {
    return () =>
      h(
        'li',
        {
          'data-message-id': props.id,
          'data-group-with-next': props.groupWithNext,
        },
        [
          props.inReplyTo &&
            h('div', { 'data-reply-quote': '' }, [
              h('a', { href: 'https://evil.example/quoted' }, 'quoted link'),
            ]),
          h('a', { href: 'https://evil.example' }, 'link'),
        ]
      );
  },
});

const UnverifiedLinkPromptStub = defineComponent({
  setup(_props, { expose }) {
    expose({ interceptClick });
  },
  template: '<div />',
});

describe('MessageList', () => {
  const mountList = messages =>
    mount(MessageList, {
      props: { currentUserId: 1, messages },
      global: {
        stubs: {
          Message: MessageStub,
          UnverifiedLinkPrompt: UnverifiedLinkPromptStub,
        },
      },
    });

  const clickLinkIn = (messageType, eventName = 'click') => {
    const wrapper = mountList([
      { id: 7, message_type: messageType, created_at: 1 },
    ]);
    wrapper.find('a').trigger(eventName, { button: 1 });
  };

  // Message 8 replies to message 7 and shows it as a quote.
  const clickQuotedLink = ({ quoted, reply }) => {
    const wrapper = mountList([
      { id: 7, message_type: quoted, created_at: 1 },
      {
        id: 8,
        message_type: reply,
        created_at: 2,
        content_attributes: { in_reply_to: 7 },
      },
    ]);
    wrapper.find('[data-reply-quote] a').trigger('click');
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
  it('checks a visitor link quoted in an agent reply', () => {
    clickQuotedLink({
      quoted: MESSAGE_TYPES.INCOMING,
      reply: MESSAGE_TYPES.OUTGOING,
    });
    expect(interceptClick).toHaveBeenCalled();
  });

  it('leaves an agent link quoted in a visitor reply alone', () => {
    clickQuotedLink({
      quoted: MESSAGE_TYPES.OUTGOING,
      reply: MESSAGE_TYPES.INCOMING,
    });
    expect(interceptClick).not.toHaveBeenCalled();
  });

  // Both messages come from the same agent within the same minute.
  const groupingOfFirst = secondIsPrivate => {
    const wrapper = mountList([
      {
        id: 7,
        message_type: MESSAGE_TYPES.OUTGOING,
        sender_id: 1,
        created_at: 60,
        private: false,
      },
      {
        id: 8,
        message_type: MESSAGE_TYPES.OUTGOING,
        sender_id: 1,
        created_at: 90,
        private: secondIsPrivate,
      },
    ]);
    return wrapper
      .find('[data-message-id="7"]')
      .attributes('data-group-with-next');
  };

  it('groups two replies from the same agent in the same minute', () => {
    expect(groupingOfFirst(false)).toBe('true');
  });

  it('keeps a reply out of the group of the private note after it', () => {
    expect(groupingOfFirst(true)).toBe('false');
  });
});
