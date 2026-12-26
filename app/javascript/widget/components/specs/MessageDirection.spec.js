import { mount } from '@vue/test-utils';
import AgentMessageBubble from '../AgentMessageBubble.vue';
import ReplyToChip from '../ReplyToChip.vue';
import UnreadMessage from '../UnreadMessage.vue';
import UserMessageBubble from '../UserMessageBubble.vue';

const persianText = 'iPhone 15 Pro در انبار موجود است.';
const englishText = 'Hello! How can I help you today?';

const mountComponent = (component, props) =>
  mount(component, {
    props,
    global: {
      stubs: { Avatar: true, FluentIcon: true },
      directives: { dompurifyHtml: () => {} },
    },
  });

describe('widget message direction', () => {
  beforeEach(() => {
    window.chatwootWebChannel = { enabledFeatures: [] };
  });

  afterEach(() => {
    delete window.chatwootWebChannel;
  });

  it.each([
    ['user message', UserMessageBubble],
    ['agent message', AgentMessageBubble],
    ['unread message', UnreadMessage],
  ])('sets the direction of the %s from its text', async (_, component) => {
    const wrapper = mountComponent(component, { message: persianText });
    const content = wrapper.find('.message-content');
    expect(content.attributes('dir')).toBe('rtl');

    await wrapper.setProps({ message: englishText });
    expect(content.attributes('dir')).toBe('ltr');
  });

  it('keeps the bubble itself in the widget direction', () => {
    const wrapper = mountComponent(UserMessageBubble, { message: persianText });

    expect(wrapper.find('.chat-bubble').attributes('dir')).toBeUndefined();
  });

  it('follows the text when switching from the translation to the original', async () => {
    const wrapper = mountComponent(AgentMessageBubble, {
      message: persianText,
      translated: true,
      messageContentAttributes: { translations: { en: englishText } },
    });
    expect(wrapper.find('.message-content').attributes('dir')).toBe('rtl');

    await wrapper.find('button').trigger('click');
    expect(wrapper.find('.message-content').attributes('dir')).toBe('ltr');
  });

  it('sets the direction of the replied message preview', () => {
    const wrapper = mountComponent(ReplyToChip, {
      replyTo: { id: 1, content: englishText },
    });

    expect(wrapper.find('.truncate').attributes('dir')).toBe('ltr');
  });
});
