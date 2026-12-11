import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import GmailSendAsAddresses from '../components/GmailSendAsAddresses.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

const syncEmailAliases = vi.fn();

const mountComponent = inbox =>
  mount(GmailSendAsAddresses, {
    props: { inbox },
    global: {
      plugins: [
        createStore({
          modules: {
            inboxes: {
              namespaced: true,
              actions: { syncEmailAliases },
            },
          },
        }),
      ],
      mocks: { $t: key => key },
      stubs: {
        SettingsToggleSection: {
          template:
            '<section><slot name="hiddenToggle" /><slot name="editor" /></section>',
        },
        NextButton: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });

describe('GmailSendAsAddresses', () => {
  beforeEach(() => {
    syncEmailAliases.mockReset();
    useAlert.mockReset();
  });

  it('lists the main address and the synced aliases', () => {
    const wrapper = mountComponent({
      id: 1,
      email: 'support@example.com',
      email_aliases: ['sales@example.com', 'billing@example.com'],
      email_aliases_synced_at: 1796860000,
    });

    const text = wrapper.text();
    expect(text).toContain('support@example.com');
    expect(text).toContain('sales@example.com');
    expect(text).toContain('billing@example.com');
    expect(text).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.LAST_SYNCED'
    );
    expect(text).not.toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.EMPTY'
    );
  });

  it('shows the empty and never-synced states', () => {
    const wrapper = mountComponent({ id: 1, email: 'support@example.com' });

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.EMPTY'
    );
    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.NEVER_SYNCED'
    );
  });

  it('refreshes the aliases and confirms', async () => {
    syncEmailAliases.mockResolvedValue();
    const wrapper = mountComponent({ id: 7, email: 'support@example.com' });

    await wrapper.find('button').trigger('click');
    await flushPromises();

    expect(syncEmailAliases).toHaveBeenCalledWith(expect.anything(), 7);
    expect(useAlert).toHaveBeenCalledWith(
      'INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.SUCCESS_MESSAGE'
    );
  });

  it('shows an error when the refresh fails', async () => {
    syncEmailAliases.mockRejectedValue(new Error('failed'));
    const wrapper = mountComponent({ id: 7, email: 'support@example.com' });

    await wrapper.find('button').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.ERROR_MESSAGE'
    );
  });
});
