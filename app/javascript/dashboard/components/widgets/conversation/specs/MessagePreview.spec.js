import { mount } from '@vue/test-utils';
import MessagePreview from '../MessagePreview.vue';
import NextMessagePreview from 'dashboard/components-next/Conversation/ConversationCard/MessagePreview.vue';

const mountPreview = (component, message, props = {}) =>
  mount(component, {
    props: {
      message: { message_type: 0, attachments: [], ...message },
      ...props,
    },
    global: { stubs: { Icon: true, 'fluent-icon': true } },
  });

const directionOf = wrapper =>
  wrapper.find('[dir]').exists()
    ? wrapper.find('[dir]').attributes('dir')
    : undefined;

describe.each([
  ['conversation card', MessagePreview],
  ['expanded conversation card', NextMessagePreview],
])('MessagePreview of the %s', (_name, component) => {
  it.each([
    ['English', 'Thanks for waiting! It may take 3-5 days.', 'ltr'],
    ['French', 'Bonjour, est-ce disponible ?', 'ltr'],
    ['Persian', 'سلام، سفارش من هنوز نرسیده است.', 'rtl'],
    ['Arabic', 'مرحبا، أين طلبي؟', 'rtl'],
    ['Hebrew', 'שלום, איפה ההזמנה שלי?', 'rtl'],
    ['Persian with a Latin first word', 'iPhone 15 دارید؟', 'rtl'],
    ['a phone number', '+98 21 1234 5678', 'ltr'],
  ])('shows %s text in its own direction', (_language, content, direction) => {
    const wrapper = mountPreview(component, { content });

    expect(wrapper.find('[dir]').text()).toBe(content);
    expect(directionOf(wrapper)).toBe(direction);
  });

  it('uses the direction of an email subject', () => {
    const wrapper = mountPreview(component, {
      content: 'سلام',
      content_attributes: { email: { subject: 'Order #1024, please.' } },
    });

    expect(wrapper.text()).toBe('Order #1024, please.');
    expect(directionOf(wrapper)).toBe('ltr');
  });

  it('keeps a phone number in reading order', () => {
    const wrapper = mountPreview(component, {
      content: 'تلفن **021-88776655** است',
    });

    expect(wrapper.text()).toBe(
      'تلفن \u2066\u202d021-88776655\u202c\u2069 است'
    );
  });

  it('keeps the interface direction for interface labels', () => {
    const attachment = mountPreview(component, {
      content: null,
      attachments: [{ file_type: 'image' }],
    });
    const sticker = mountPreview(component, {
      content: 'Hello!',
      content_type: 'sticker',
    });

    expect(directionOf(attachment)).toBeUndefined();
    expect(directionOf(sticker)).toBeUndefined();
  });
});
