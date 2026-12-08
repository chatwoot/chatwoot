import { mount } from '@vue/test-utils';
import IdentityValidationMethods from '../components/IdentityValidationMethods.vue';

const isFeatureEnabled = vi.fn();

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ isCloudFeatureEnabled: isFeatureEnabled }),
}));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({
    replaceInstallationName: text => `branded ${text}`,
  }),
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

const HMAC_LABEL =
  'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.HMAC.LABEL';

const mountComponent = () =>
  mount(IdentityValidationMethods, {
    props: { inbox: { id: 2 } },
    global: {
      mocks: { $t: key => key },
      stubs: {
        HmacSecretKey: { template: '<div class="hmac-secret-key" />' },
        SigningKeys: { template: '<div class="signing-keys" />' },
        Banner: { template: '<div class="banner"><slot /></div>' },
        TabBar: {
          props: ['tabs', 'initialActiveTab'],
          emits: ['tabChanged'],
          template: `<div class="tab-bar">
            <button v-for="tab in tabs" :key="tab.key" @click="$emit('tabChanged', tab)">{{ tab.label }}</button>
          </div>`,
        },
      },
    },
  });

const isShown = element =>
  element.exists() &&
  element.element.closest('[style*="display: none"]') === null;

describe('IdentityValidationMethods', () => {
  beforeEach(() => {
    isFeatureEnabled.mockReturnValue(true);
  });

  it('shows only the HMAC secret when the account does not have signed tokens', () => {
    isFeatureEnabled.mockReturnValue(false);

    const wrapper = mountComponent();

    expect(wrapper.find('.tab-bar').exists()).toBe(false);
    expect(wrapper.find('.signing-keys').exists()).toBe(false);
    expect(wrapper.find('.banner').exists()).toBe(false);
    expect(isShown(wrapper.find('.hmac-secret-key'))).toBe(true);
  });

  it('opens on the signed token tab when the account has signed tokens', () => {
    const wrapper = mountComponent();

    expect(wrapper.find('.tab-bar').exists()).toBe(true);
    expect(wrapper.text()).toContain(
      'branded INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.SIGNED_TOKEN.DESCRIPTION'
    );
    expect(isShown(wrapper.find('.signing-keys'))).toBe(true);
    expect(isShown(wrapper.find('.hmac-secret-key'))).toBe(false);
    expect(wrapper.find('a[href="https://chwt.app/hc/jwt-id"]').exists()).toBe(
      true
    );
  });

  it('shows the HMAC secret with the deprecation notice on the HMAC tab', async () => {
    const wrapper = mountComponent();

    await wrapper
      .findAll('.tab-bar button')
      .find(button => button.text() === HMAC_LABEL)
      .trigger('click');

    expect(isShown(wrapper.find('.hmac-secret-key'))).toBe(true);
    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.HMAC.DESCRIPTION'
    );
    expect(wrapper.find('.banner').text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.HMAC_DEPRECATED'
    );
    expect(isShown(wrapper.find('.signing-keys'))).toBe(false);
  });
});
