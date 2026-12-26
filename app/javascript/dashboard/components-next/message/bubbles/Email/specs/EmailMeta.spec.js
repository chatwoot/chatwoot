import { defineComponent, h, ref } from 'vue';
import { mount } from '@vue/test-utils';
import EmailMeta from '../EmailMeta.vue';
import { provideMessageContext } from '../../../provider.js';

const mountMeta = email => {
  const Host = defineComponent({
    setup() {
      provideMessageContext({
        contentAttributes: ref({ email }),
        status: ref('sent'),
        sender: ref({}),
      });
      return () => h(EmailMeta);
    },
  });

  return mount(Host);
};

describe('EmailMeta', () => {
  it('keeps a phone number in order at the start of an RTL subject', () => {
    const wrapper = mountMeta({ subject: '021 8877 6655 تلفن' });

    expect(wrapper.find('bdi').text()).toBe(
      '\u2066\u202d021 8877 6655\u202c\u2069 تلفن'
    );
  });
});
