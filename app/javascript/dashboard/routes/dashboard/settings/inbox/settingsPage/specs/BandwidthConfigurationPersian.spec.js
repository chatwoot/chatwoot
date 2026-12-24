import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import BandwidthConfiguration from '../BandwidthConfiguration.vue';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));

withFullI18n('fa');

const inbox = {
  id: 42,
  channel_type: 'Channel::Sms',
  bandwidth_oauth_enabled: true,
  provider_config: {
    account_id: 'ACC',
    application_id: 'APP',
    client_id: 'CLIENT',
  },
  callback_webhook_url: 'https://example.test/webhook',
};

const mountConfiguration = async () => {
  const store = createStore({ modules: { inboxes: { namespaced: true } } });
  vi.spyOn(store, 'dispatch').mockResolvedValue(inbox);

  const wrapper = mount(BandwidthConfiguration, {
    props: { inbox },
    global: {
      plugins: [store],
      stubs: {
        SettingsFieldSection: {
          props: ['label', 'helpText'],
          template:
            '<section><h3>{{ label }}</h3><p>{{ helpText }}</p><slot /></section>',
        },
        NextInput: {
          props: ['modelValue', 'readonly', 'disabled'],
          emits: ['update:modelValue'],
          template:
            '<input :value="modelValue" :readonly="readonly" :disabled="disabled" @input="$emit(\'update:modelValue\', $event.target.value)" />',
        },
        NextButton: {
          props: ['label', 'disabled'],
          template: '<button :disabled="disabled">{{ label }}</button>',
        },
        BandwidthCallbackAuth: true,
        'woot-code': true,
      },
    },
  });

  await flushPromises();
  return { store, wrapper };
};

describe('Bandwidth OAuth settings in Persian', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('shows the OAuth replacement description and save button, then the saved toast', async () => {
    const { store, wrapper } = await mountConfiguration();

    expect(wrapper.text()).toContain(
      'این صندوق ورودی از OAuth استفاده می‌کند.'
    );
    expect(wrapper.find('button[type="submit"]').text()).toBe(
      'تأیید و ذخیره اعتبارنامه‌ها'
    );

    await wrapper.findAll('input').at(3).setValue('client-secret');
    await wrapper.find('form').trigger('submit');
    await flushPromises();

    expect(store.dispatch).toHaveBeenCalledWith(
      'inboxes/updateInbox',
      expect.objectContaining({ id: inbox.id })
    );
    expect(alert).toHaveBeenCalledWith(
      'اعتبارنامه‌های OAuth مربوط به Bandwidth ذخیره شد.'
    );
  });
});
