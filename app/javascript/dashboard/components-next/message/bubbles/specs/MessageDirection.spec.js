import { defineComponent, h, ref } from 'vue';
import { mount } from '@vue/test-utils';
import BaseBubble from '../Base.vue';
import FormattedContent from '../Text/FormattedContent.vue';
import { provideMessageContext } from '../../provider.js';
import { MESSAGE_VARIANTS, ORIENTATION } from '../../constants';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountInMessage = (component, { props = {}, inReplyTo = null } = {}) => {
  const TestHost = defineComponent({
    setup() {
      provideMessageContext({
        variant: ref(MESSAGE_VARIANTS.USER),
        orientation: ref(ORIENTATION.LEFT),
        inReplyTo: ref(inReplyTo),
        shouldGroupWithNext: ref(true),
        id: ref(1),
        isCaptainMessage: ref(false),
        showingOriginal: ref(false),
      });
      return () => h(component, props);
    },
  });

  return mount(TestHost, {
    global: { directives: { dompurifyHtml: () => {} } },
  });
};

describe('message direction', () => {
  it.each([
    ['Hello! How can I help you today?', 'ltr'],
    ['iPhone 15 Pro در انبار موجود است.', 'rtl'],
    ['👍', undefined],
  ])('sets the direction of the message from its text: %s', (content, dir) => {
    const wrapper = mountInMessage(FormattedContent, { props: { content } });

    expect(wrapper.find('.prose-bubble').attributes('dir')).toBe(dir);
  });

  it('sets the direction of the quoted message from the quoted text', () => {
    const wrapper = mountInMessage(BaseBubble, {
      inReplyTo: { id: 2, content: 'سلام، وقت بخیر!' },
    });

    expect(
      wrapper.find('[data-reply-quote] .prose-bubble').attributes('dir')
    ).toBe('rtl');
  });
});
