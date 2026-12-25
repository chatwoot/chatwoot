import { mount } from '@vue/test-utils';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import ChatHeaderExpanded from '../ChatHeaderExpanded.vue';

describe('ChatHeaderExpanded', () => {
  it('keeps the phone number of an RTL welcome heading in order', async () => {
    const wrapper = mount(ChatHeaderExpanded, {
      props: { introHeading: '021 8877 6655 تلفن' },
      global: { plugins: [VueDOMPurifyHTML], stubs: { HeaderActions: true } },
    });
    const heading = wrapper.find('h2');
    expect(heading.html()).toContain('<bdo dir="ltr">021 8877 6655</bdo> تلفن');

    await wrapper.setProps({ showPopoutButton: true });
    expect(heading.findAll('bdo')).toHaveLength(1);

    await wrapper.setProps({
      introHeading: 'تلفن <a href="tel:02144332211">021 4433 2211</a>',
    });
    expect(heading.find('a').html()).toBe(
      '<a href="tel:02144332211"><bdo dir="ltr">021 4433 2211</bdo></a>'
    );
  });
});
