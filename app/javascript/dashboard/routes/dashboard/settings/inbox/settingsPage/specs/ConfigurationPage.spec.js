import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConfigurationPage from '../ConfigurationPage.vue';
import SmtpSettings from '../../SmtpSettings.vue';
import HmacSecretKey from '../components/HmacSecretKey.vue';
import IdentityValidationMethods from '../components/IdentityValidationMethods.vue';
import SettingsAccordion from 'dashboard/components-next/Settings/SettingsAccordion.vue';

const isSignedIdentityEnabled = { value: false };

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: vi.fn(),
  }),
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: () => isSignedIdentityEnabled.value,
  }),
}));

const mountComponent = inbox =>
  shallowMount(ConfigurationPage, {
    props: { inbox },
    global: {
      plugins: [
        createStore({
          getters: {
            'globalConfig/isOnChatwootCloud': () => true,
          },
        }),
      ],
      mocks: {
        $t: key => key,
      },
      stubs: {
        SettingsFieldSection: {
          template: '<section><slot /></section>',
        },
        NextButton: {
          template: '<button><slot /></button>',
        },
        'woot-code': true,
        'woot-input': true,
        WhatsappBusinessManagementToken: true,
      },
    },
  });

describe('ConfigurationPage', () => {
  beforeEach(() => {
    isSignedIdentityEnabled.value = false;
  });

  it('shows only the HMAC secret on API inboxes without signed identity', () => {
    const wrapper = mountComponent({ channel_type: 'Channel::Api' });

    expect(wrapper.findComponent(HmacSecretKey).exists()).toBe(true);
    expect(wrapper.findComponent(IdentityValidationMethods).exists()).toBe(
      false
    );
  });

  it('shows both identity validation methods on API inboxes with signed identity', () => {
    isSignedIdentityEnabled.value = true;
    const wrapper = mountComponent({ channel_type: 'Channel::Api' });

    expect(wrapper.findComponent(IdentityValidationMethods).exists()).toBe(
      true
    );
    expect(wrapper.findComponent(HmacSecretKey).exists()).toBe(false);
  });

  it('keeps identity validation mounted while its section is collapsed', () => {
    const wrapper = mountComponent({ channel_type: 'Channel::WebWidget' });

    expect(wrapper.findComponent(SettingsAccordion).props('keepMounted')).toBe(
      true
    );
  });

  it.each([false, true])(
    'shows SMTP settings for email inboxes when IMAP is %s',
    imapEnabled => {
      const inbox = {
        channel_type: 'Channel::Email',
        imap_enabled: imapEnabled,
      };
      const wrapper = mountComponent(inbox);

      expect(wrapper.findComponent(SmtpSettings).exists()).toBe(true);
      expect(wrapper.findComponent(SmtpSettings).props('inbox')).toEqual(inbox);
    }
  );

  it('shows the WhatsApp reconfigure option for embedded signup inboxes without checking account feature flags', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: {
        source: 'embedded_signup',
        webhook_verify_token: 'verify-token',
      },
    });

    expect(wrapper.vm.showWhatsAppReconfigure).toBe(true);
    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_RECONFIGURE_BUTTON'
    );
  });

  it('does not show the WhatsApp reconfigure option for manual WhatsApp inboxes', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: {
        source: 'manual_setup_v2',
        webhook_verify_token: 'verify-token',
      },
    });

    expect(wrapper.vm.showWhatsAppReconfigure).toBe(false);
  });
});
