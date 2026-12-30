import { mount } from '@vue/test-utils';
import FooterReplyTo from '../FooterReplyTo.vue';

const mountBar = inReplyTo =>
  mount(FooterReplyTo, {
    props: { inReplyTo },
    global: { stubs: { FluentIcon: true }, mocks: { $t: key => key } },
  });

describe('FooterReplyTo', () => {
  it.each([
    ['Persian', 'iPhone 15 Pro در انبار موجود است.', 'rtl'],
    ['English', 'Hello! How can I help you today?', 'ltr'],
  ])('cuts off a %s message at its own end', (_, content, direction) => {
    const wrapper = mountBar({ content });
    const text = wrapper.find('.truncate');

    expect(text.attributes('dir')).toBe(direction);
    expect(text.text()).toBe(content);
  });

  it('keeps the label out of the part that can be cut off', () => {
    const wrapper = mountBar({ content: 'سلام' });

    expect(wrapper.find('strong').text()).toBe('FOOTER_REPLY_TO.REPLY_TO');
    expect(wrapper.find('.truncate strong').exists()).toBe(false);
  });

  it('keeps a phone number in reading order', () => {
    const wrapper = mountBar({ content: 'تلفن 021-88776655 است' });

    expect(wrapper.find('.truncate').text()).toBe(
      'تلفن \u2066\u202d021-88776655\u202c\u2069 است'
    );
  });

  it('shows the attachment type in the widget direction', () => {
    const wrapper = mountBar({ attachments: [{ file_type: 'image' }] });

    expect(wrapper.find('.truncate').attributes('dir')).toBeUndefined();
    expect(wrapper.find('.truncate').text()).toBe('ATTACHMENTS.image.CONTENT');
  });
});
