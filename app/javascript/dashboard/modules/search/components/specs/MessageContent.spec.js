import { mount } from '@vue/test-utils';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import MessageContent from '../MessageContent.vue';

describe('MessageContent', () => {
  it('keeps a phone number in order while a part of it is highlighted', () => {
    const wrapper = mount(MessageContent, {
      props: {
        message: { content: '021 8877 6655 تلفن' },
        searchTerm: '8877',
      },
      global: { plugins: [VueDOMPurifyHTML] },
    });

    expect(wrapper.find('.searchkey--highlight').text()).toBe('8877');
    expect(wrapper.find('.message-content').text()).toBe(
      '\u2066\u202d021 8877 6655\u202c\u2069 تلفن'
    );
  });
});
