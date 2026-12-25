import { defineComponent, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import EmailBubble from '../Index.vue';
import { provideMessageContext } from '../../../provider.js';
import { MESSAGE_TYPES } from '../../../constants';

vi.mock('dashboard/composables/useTranslations', async () => {
  const { ref: makeRef } = await import('vue');
  return {
    useTranslations: () => ({
      hasTranslations: makeRef(false),
      translationContent: makeRef(''),
    }),
  };
});

const html = '<p>Latest reply</p><div class="gmail_quote">Older reply</div>';

const mountBubble = (contentAttributes, mountOptions = {}) => {
  const Host = defineComponent({
    components: { EmailBubble },
    setup() {
      provideMessageContext({
        content: ref('Latest reply'),
        contentAttributes: ref({
          email: {
            htmlContent: { full: html },
            textContent: { full: 'Latest reply' },
          },
          ...contentAttributes,
        }),
        attachments: ref([]),
        messageType: ref(MESSAGE_TYPES.OUTGOING),
        showingOriginal: ref(false),
      });
    },
    template: '<EmailBubble />',
  });

  return mount(Host, {
    ...mountOptions,
    global: {
      mocks: { $store: { getters: { getSelectedChatAttachments: [] } } },
      stubs: {
        BaseBubble: { template: '<div><slot /></div>' },
        EmailMeta: true,
        AttachmentChips: true,
        TranslationToggle: true,
        Icon: true,
      },
    },
  });
};

describe('Email bubble', () => {
  it('collapses quoted history behind the toggle for regular emails', () => {
    const wrapper = mountBubble({});
    const letter = wrapper.find('.letter-render');

    expect(letter.text()).toContain('Latest reply');
    expect(letter.text()).not.toContain('Older reply');
    expect(wrapper.text()).toContain('CHAT_LIST.SHOW_QUOTED_TEXT');
  });

  it('shows the full body for a forwarded email', () => {
    const wrapper = mountBubble({ forwardedMessageId: 501 });
    const letter = wrapper.find('.letter-render');

    expect(letter.text()).toContain('Latest reply');
    expect(letter.text()).toContain('Older reply');
    expect(wrapper.text()).not.toContain('CHAT_LIST.SHOW_QUOTED_TEXT');
  });

  it.each([
    ['ltr', 'Hello Goudarz, your order has shipped.'],
    ['rtl', 'سلام ساناز، سفارش شما ارسال شد.'],
  ])('shows an email in the direction of its text: %s', (dir, full) => {
    const wrapper = mountBubble({
      email: {
        htmlContent: { full: `<div dir="ltr">${full}</div>` },
        textContent: { full },
      },
    });

    expect(wrapper.find(`[dir="${dir}"] > .letter-render`).exists()).toBe(true);
  });

  describe('text colours set by the sender', () => {
    const DARK_BUBBLE = 'rgb(39, 42, 45)';
    const LIGHT_BUBBLE = 'rgb(232, 232, 236)';
    const darkTextEmail = {
      email: {
        htmlContent: {
          full: '<p style="color: rgb(33, 33, 33)">Thanks for the update</p>',
        },
        textContent: { full: 'Thanks for the update' },
      },
    };
    let bubble;
    let wrapper;

    const showTheme = async theme => {
      bubble.style.backgroundColor =
        theme === 'dark' ? DARK_BUBBLE : LIGHT_BUBBLE;
      document.body.classList.toggle('dark', theme === 'dark');
      await flushPromises();
    };

    const paragraphColor = () =>
      getComputedStyle(wrapper.find('.letter-render p').element).color;

    beforeEach(() => {
      bubble = document.createElement('div');
      document.body.append(bubble);
    });

    afterEach(() => {
      wrapper.unmount();
      bubble.remove();
      document.body.classList.remove('dark');
    });

    it('makes dark text readable on the dark bubble', async () => {
      await showTheme('dark');
      wrapper = mountBubble(darkTextEmail, { attachTo: bubble });

      expect(paragraphColor()).toBe('rgb(222, 222, 222)');
    });

    it('checks the colours again when the theme changes', async () => {
      await showTheme('dark');
      wrapper = mountBubble(darkTextEmail, { attachTo: bubble });
      expect(paragraphColor()).toBe('rgb(222, 222, 222)');

      await showTheme('light');
      expect(paragraphColor()).toBe('rgb(33, 33, 33)');

      await showTheme('dark');
      expect(paragraphColor()).toBe('rgb(222, 222, 222)');
    });
  });
});
