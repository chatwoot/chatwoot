import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConfigurationPage from '../ConfigurationPage.vue';
import SmtpSettings from '../../SmtpSettings.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: vi.fn(),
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
  it('shows the forwarding address after IMAP is disabled, even with a saved server', async () => {
    const inbox = {
      channel_type: 'Channel::Email',
      forwarding_enabled: true,
      forward_to_email: 'inbox@mail.example.com',
      imap_enabled: true,
      imap_address: 'imap.example.com',
    };
    const wrapper = mountComponent(inbox);
    expect(wrapper.find('woot-code-stub').exists()).toBe(false);
    await wrapper.setProps({ inbox: { ...inbox, imap_enabled: false } });

    expect(wrapper.get('woot-code-stub').attributes('script')).toBe(
      inbox.forward_to_email
    );
    expect(wrapper.findComponent({ name: 'ImapSettings' }).exists()).toBe(true);
  });

  it.each([true, false])(
    'keeps IMAP setup available for unconfigured inboxes when forwarding availability is %s',
    forwardingEnabled => {
      const wrapper = mountComponent({
        channel_type: 'Channel::Email',
        forwarding_enabled: forwardingEnabled,
        imap_enabled: false,
        imap_address: '',
      });

      expect(wrapper.findComponent({ name: 'ImapSettings' }).exists()).toBe(
        true
      );
      expect(wrapper.findComponent({ name: 'SmtpSettings' }).exists()).toBe(
        true
      );
    }
  );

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
