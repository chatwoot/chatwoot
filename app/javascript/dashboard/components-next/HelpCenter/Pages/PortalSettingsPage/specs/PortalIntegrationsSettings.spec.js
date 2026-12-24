import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import PortalIntegrationsSettings from '../PortalIntegrationsSettings.vue';

const isCloud = ref(true);

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ getters: { 'inboxes/getInboxes': [] } }),
  useMapGetter: key =>
    key === 'globalConfig/isOnChatwootCloud'
      ? isCloud
      : ref(() => ({ isUpdating: false })),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(true) }),
}));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: value => value }),
}));

const integrationPrefix = 'HELP_CENTER.PORTAL_SETTINGS.INTEGRATIONS';
const tooltipText = `${integrationPrefix}.CUSTOM_DOMAIN_TOOLTIP`;
const activePortal = {
  id: 1,
  slug: 'test-portal',
  custom_domain: null,
  config: {
    analytics: { gtm_container_id: 'GTM-TEST', ga4_measurement_id: 'G-TEST' },
  },
};

const mountSettings = () =>
  mount(PortalIntegrationsSettings, {
    props: { activePortal },
    global: {
      stubs: { ComboBox: true, Button: true },
    },
  });

describe('PortalIntegrationsSettings Google tracking cue', () => {
  it('shows an info icon only for GTM and GA4 on Cloud, without changing either input', () => {
    isCloud.value = true;
    const wrapper = mountSettings();
    const infoIcons = wrapper.findAll(`[aria-label="${tooltipText}"]`);

    expect(infoIcons).toHaveLength(2);
    expect(infoIcons[0].element.closest('h6').textContent).toContain(
      `${integrationPrefix}.GTM.TITLE`
    );
    expect(infoIcons[1].element.closest('h6').textContent).toContain(
      `${integrationPrefix}.GA4.TITLE`
    );
    expect(wrapper.get('input[placeholder*="GTM"]').element.disabled).toBe(
      false
    );
    expect(wrapper.get('input[placeholder*="GA4"]').element.disabled).toBe(
      false
    );
    expect(wrapper.get('input[placeholder*="GTM"]').element.value).toBe(
      'GTM-TEST'
    );
    expect(wrapper.get('input[placeholder*="GA4"]').element.value).toBe(
      'G-TEST'
    );
  });

  it('does not show the Cloud tracking cue on self-hosted installations', () => {
    isCloud.value = false;
    const wrapper = mountSettings();

    expect(wrapper.findAll(`[aria-label="${tooltipText}"]`)).toHaveLength(0);
  });
});
