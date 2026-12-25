import { nextTick } from 'vue';
import { shallowMount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { createStore } from 'vuex';
import AgentMessage from '../AgentMessage.vue';
import UserMessage from '../UserMessage.vue';

describe('widget message timestamps follow SDK locale changes', () => {
  const timestamp = 1612971343; // Feb 10 2021, 15:35 UTC
  let i18n;

  beforeEach(() => {
    document.documentElement.lang = 'fa';
    window.chatwootWebChannel = {
      avatarUrl: '',
      enabledFeatures: [],
      websiteName: 'Acme',
    };
    i18n = createI18n({
      legacy: false,
      locale: 'fa',
      fallbackLocale: 'en',
      messages: { en: {}, fa: {} },
    });
  });

  afterEach(() => {
    document.documentElement.lang = 'en';
    delete window.chatwootWebChannel;
  });

  it('reformats existing agent message times after switching from fa to en', async () => {
    const wrapper = shallowMount(AgentMessage, {
      props: {
        message: {
          id: 1,
          created_at: timestamp,
          content: 'سلام',
          content_attributes: {},
          content_type: 'text',
          message_type: 1,
          attachments: [],
        },
      },
      global: { plugins: [i18n] },
    });

    expect(wrapper.vm.readableTime).toContain('بهمن');
    expect(wrapper.vm.readableTime).toContain('۱۳۹۹');

    // Mirrors $chatwoot.setLocale('en') updating the widget i18n locale.
    i18n.global.locale.value = 'en';
    await nextTick();

    expect(wrapper.vm.readableTime).toBe('Feb 10 2021, 3:35 PM');
    wrapper.unmount();
  });

  it('reformats existing user message times after switching from fa to en', async () => {
    const store = createStore({
      modules: {
        appConfig: {
          namespaced: true,
          getters: { getWidgetColor: () => '#1f93ff' },
        },
      },
    });
    const wrapper = shallowMount(UserMessage, {
      props: {
        message: {
          id: 2,
          created_at: timestamp,
          content: 'سلام',
          content_attributes: {},
          content_type: 'text',
          message_type: 0,
          attachments: [],
        },
      },
      global: { plugins: [i18n, store] },
    });

    expect(wrapper.vm.readableTime).toBe('۱۵:۳۵');

    i18n.global.locale.value = 'en';
    await nextTick();

    expect(wrapper.vm.readableTime).toBe('3:35 PM');
    wrapper.unmount();
  });
});
