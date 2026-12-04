import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import integrations from 'dashboard/i18n/locale/en/integrations.json';
import DocumentSyncStatus from './DocumentSyncStatus.vue';

const tooltip = {
  mounted(el, binding) {
    el.dataset.tooltip = binding.value.content;
  },
  updated(el, binding) {
    el.dataset.tooltip = binding.value.content;
  },
};

const mountStatus = (props = {}) =>
  mount(DocumentSyncStatus, {
    props,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'en',
          messages: { en: integrations },
        }),
      ],
      directives: { tooltip },
      stubs: { Icon: true, Button: true, Spinner: true },
    },
  });

describe('DocumentSyncStatus', () => {
  it('shows the failure reason in the tooltip of a failed document', () => {
    const wrapper = mountStatus({ status: 'failed', errorCode: 'not_found' });

    expect(wrapper.text()).toBe('Failed to sync');
    expect(wrapper.element.dataset.tooltip).toBe(
      'Failed to sync: Page not found'
    );
  });
});
