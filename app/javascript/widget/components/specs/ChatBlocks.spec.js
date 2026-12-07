import { nextTick } from 'vue';
import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import { IFrameHelper } from 'widget/helpers/utils';
import ChatBlocks from '../template/ChatBlocks.vue';

vi.mock('widget/helpers/utils', () => ({
  IFrameHelper: { sendMessage: vi.fn(), isIFrame: vi.fn(() => true) },
}));

const sendMessage = vi.fn();
const store = createStore({
  modules: {
    conversationAttributes: {
      namespaced: true,
      state: { status: 'open' },
      getters: { getConversationParams: state => state },
    },
    appConfig: {
      namespaced: true,
      getters: { getWidgetColor: () => '#1f93ff' },
    },
    conversation: {
      namespaced: true,
      actions: { sendMessage: (_, payload) => sendMessage(payload) },
    },
  },
});

const mountBlocks = blocks =>
  mount(ChatBlocks, {
    props: { blocks },
    global: {
      plugins: [store, VueDOMPurifyHTML],
      mocks: { $t: key => key },
    },
  });

describe('ChatBlocks', () => {
  beforeEach(() => {
    sendMessage.mockClear();
    IFrameHelper.sendMessage.mockClear();
    IFrameHelper.isIFrame.mockReturnValue(true);
    store.state.conversationAttributes.status = 'open';
    window.chatwootWebChannel = { allowMessagesAfterResolved: false };
  });

  it('renders known blocks and ignores unknown ones', () => {
    const wrapper = mountBlocks([
      { type: 'header', text: 'GBP account', subtext: '••••6789' },
      { type: 'stat', label: 'Available balance', value: '£1,240.50' },
      { type: 'fields', items: [{ label: 'Ledger', value: '£1,310.50' }] },
      {
        type: 'list',
        items: [
          {
            icon: 'arrow-up-right',
            title: 'Chidi Okafor',
            value: '−£250.00',
            badge: { text: 'Processing', tone: 'warning' },
          },
        ],
      },
      { type: 'notice', icon: 'mail', tone: 'info', text: 'Statement sent' },
      { type: 'not_a_block', text: 'should not render' },
    ]);

    const text = wrapper.text();
    [
      'GBP account',
      '£1,240.50',
      'Ledger',
      'Chidi Okafor',
      'Processing',
      'Statement sent',
    ].forEach(value => expect(text).toContain(value));
    expect(text).not.toContain('should not render');
  });

  it('shows bot values as text, never as HTML', () => {
    const wrapper = mountBlocks([
      { type: 'header', text: '<b>bold</b><img src=x onerror=alert(1)>' },
      { type: 'text', text: 'Hello <script>alert(1)</script>' },
    ]);

    expect(wrapper.find('b').exists()).toBe(false);
    expect(wrapper.find('img').exists()).toBe(false);
    expect(wrapper.find('script').exists()).toBe(false);
    expect(wrapper.text()).toContain('<b>bold</b>');
  });

  it('sends a reply action as the customer message and disables the block', async () => {
    const wrapper = mountBlocks([
      {
        type: 'actions',
        items: [{ type: 'reply', text: '₦1,000', value: 'I will take ₦1,000' }],
      },
    ]);

    const button = wrapper.find('button');
    await button.trigger('click');

    expect(sendMessage).toHaveBeenCalledWith({ content: 'I will take ₦1,000' });
    expect(button.attributes('disabled')).toBeDefined();
  });

  it('only links to http(s) URLs', () => {
    const wrapper = mountBlocks([
      {
        type: 'actions',
        items: [
          { type: 'link', text: 'Terms', url: 'https://example.com/terms' },
          // eslint-disable-next-line no-script-url
          { type: 'link', text: 'Bad', url: 'javascript:alert(1)' },
        ],
      },
      // eslint-disable-next-line no-script-url
      { type: 'image', url: 'javascript:alert(1)' },
    ]);

    const links = wrapper.findAll('a');
    expect(links).toHaveLength(1);
    expect(links[0].attributes('href')).toBe('https://example.com/terms');
    expect(links[0].attributes('rel')).toContain('noopener');
    expect(wrapper.find('img').exists()).toBe(false);
  });

  it('posts secure input to the host page instead of the conversation', async () => {
    const wrapper = mountBlocks([
      { type: 'secure_input', label: 'PIN', length: 4, payload: 'verify_pin' },
    ]);

    const input = wrapper.find('input');
    input.element.value = '12a34';
    await input.trigger('input');

    expect(IFrameHelper.sendMessage).toHaveBeenCalledWith({
      event: 'postback',
      data: { payload: 'verify_pin', value: '1234' },
    });
    expect(sendMessage).not.toHaveBeenCalled();
    expect(input.attributes('type')).toBe('password');
  });

  it('uses the inbox widget colour for actions', () => {
    const wrapper = mountBlocks([
      {
        type: 'actions',
        items: [{ type: 'postback', text: 'Go', payload: 'go' }],
      },
    ]);

    expect(wrapper.find('button').attributes('style')).toContain(
      'color: rgb(31, 147, 255)'
    );
  });

  it('renders nothing when no block can be shown', () => {
    const wrapper = mountBlocks([
      { type: 'future_block', text: 'Later' },
      // eslint-disable-next-line no-script-url
      { type: 'image', url: 'javascript:alert(1)' },
      { type: 'header', text: '  ' },
      { type: 'list', items: [] },
    ]);

    expect(wrapper.html()).not.toContain('<div');
  });

  it('leaves out postback controls in the popout window', () => {
    IFrameHelper.isIFrame.mockReturnValue(false);
    const wrapper = mountBlocks([
      {
        type: 'actions',
        items: [
          { type: 'postback', text: 'Go', payload: 'go' },
          { type: 'reply', text: 'Talk to a person' },
        ],
      },
      { type: 'secure_input', label: 'PIN', length: 4, payload: 'verify_pin' },
    ]);

    expect(wrapper.findAll('button').map(button => button.text())).toEqual([
      'Talk to a person',
    ]);
    expect(wrapper.find('input').exists()).toBe(false);
  });

  it('hides reply actions when the resolved conversation is closed to replies', () => {
    store.state.conversationAttributes.status = 'resolved';
    const blocks = [
      {
        type: 'actions',
        items: [
          { type: 'reply', text: 'Yes' },
          { type: 'link', text: 'Terms', url: 'https://example.com/terms' },
        ],
      },
    ];

    expect(mountBlocks(blocks).findAll('button')).toHaveLength(0);
    expect(mountBlocks(blocks).find('a').exists()).toBe(true);

    window.chatwootWebChannel = { allowMessagesAfterResolved: true };
    expect(mountBlocks(blocks).findAll('button')).toHaveLength(1);
  });

  it('keeps a used block disabled when an earlier block is hidden', async () => {
    const wrapper = mountBlocks([
      { type: 'actions', items: [{ type: 'reply', text: 'Yes' }] },
      {
        type: 'actions',
        items: [{ type: 'postback', text: 'Go', payload: 'go' }],
      },
      {
        type: 'actions',
        items: [{ type: 'postback', text: 'Stop', payload: 'stop' }],
      },
    ]);
    await wrapper.findAll('button')[1].trigger('click');

    store.state.conversationAttributes.status = 'resolved';
    await nextTick();

    const buttons = wrapper.findAll('button');
    expect(buttons.map(button => button.text())).toEqual(['Go', 'Stop']);
    expect(buttons[0].attributes('disabled')).toBeDefined();
    expect(buttons[1].attributes('disabled')).toBeUndefined();
  });

  it('leaves out actions without a label or target', () => {
    const wrapper = mountBlocks([
      {
        type: 'actions',
        items: [
          { type: 'reply', value: 'No label' },
          { type: 'reply', text: '  ' },
          { type: 'link', text: 'No URL' },
          { type: 'postback', text: 'No payload' },
        ],
      },
    ]);

    expect(wrapper.html()).not.toContain('<div');
  });
});
