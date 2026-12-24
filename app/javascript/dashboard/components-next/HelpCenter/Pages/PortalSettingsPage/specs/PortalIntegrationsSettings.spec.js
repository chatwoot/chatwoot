import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import PortalIntegrationsSettings from '../PortalIntegrationsSettings.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ getters: { 'inboxes/getInboxes': [] } }),
  useMapGetter: () => ref(() => ({ isUpdating: false })),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(true) }),
}));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: value => value }),
}));

const integrationPrefix = 'HELP_CENTER.PORTAL_SETTINGS.INTEGRATIONS';
const activePortal = {
  id: 1,
  slug: 'test-portal',
  custom_domain: null,
  config: {
    analytics: { gtm_container_id: 'GTM-TEST', ga4_measurement_id: 'G-TEST' },
  },
};

const stubs = {
  IntegrationCard: { template: '<div><slot /></div>' },
  ComboBox: true,
  Button: {
    props: ['disabled'],
    template: '<button :disabled="disabled" />',
  },
};

const mountSettings = (overrides = {}) =>
  mount(PortalIntegrationsSettings, {
    props: { activePortal: { ...activePortal, ...overrides } },
    global: { stubs },
  });

const input = (wrapper, provider) =>
  wrapper.get(
    `input[placeholder="${integrationPrefix}.${provider}.PLACEHOLDER"]`
  );

describe('PortalIntegrationsSettings Google tags', () => {
  it('disables only Google tag inputs without a custom domain and preserves stored IDs', () => {
    const wrapper = mountSettings();

    expect(input(wrapper, 'GTM').element.disabled).toBe(true);
    expect(input(wrapper, 'GA4').element.disabled).toBe(true);
    expect(input(wrapper, 'HOTJAR').element.disabled).toBe(false);
    expect(input(wrapper, 'GTM').element.value).toBe('GTM-TEST');
    expect(input(wrapper, 'GA4').element.value).toBe('G-TEST');
    expect(wrapper.text()).toContain(
      `${integrationPrefix}.CUSTOM_DOMAIN_REQUIRED`
    );
  });

  it('retains existing Google IDs when saving an unrelated analytics setting', async () => {
    const wrapper = mountSettings();

    await input(wrapper, 'HOTJAR').setValue('12345');
    await wrapper.get('button').trigger('click');

    expect(wrapper.emitted('updatePortalConfiguration')[0][0].config).toEqual({
      analytics: {
        gtm_container_id: 'GTM-TEST',
        ga4_measurement_id: 'G-TEST',
        hotjar_site_id: '12345',
      },
    });
  });

  it('enables both Google tag inputs with a configured custom domain', async () => {
    const wrapper = mountSettings();

    await wrapper.setProps({
      activePortal: { ...activePortal, custom_domain: 'help.customer.example' },
    });

    expect(input(wrapper, 'GTM').element.disabled).toBe(false);
    expect(input(wrapper, 'GA4').element.disabled).toBe(false);
    expect(wrapper.text()).not.toContain(
      `${integrationPrefix}.CUSTOM_DOMAIN_REQUIRED`
    );
  });
});
