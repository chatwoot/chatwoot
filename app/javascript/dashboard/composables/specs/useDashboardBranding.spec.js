import { ref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useDashboardBranding } from '../useDashboardBranding';
import { getters as globalConfigGetters } from 'shared/store/globalConfig';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: vi.fn(),
}));

describe('useDashboardBranding', () => {
  let globalConfig;

  beforeEach(() => {
    globalConfig = ref({
      installationName: 'Chatwoot',
      logo: '/brand-assets/logo.svg',
      logoDark: '/brand-assets/logo_dark.svg',
      logoThumbnail: '/brand-assets/logo_thumbnail.svg',
    });
    useMapGetter.mockReturnValue(globalConfig);
  });

  it('displays Anura for the default installation without changing its configuration', () => {
    const branding = useDashboardBranding();

    expect(branding.installationDisplayName.value).toBe('Anura Connect');
    expect(branding.logo.value).toBe('/brand-assets/anura-logo.svg');
    expect(branding.logoDark.value).toBe('/brand-assets/anura-logo-dark.svg');
    expect(branding.logoThumbnail.value).toBe(
      '/brand-assets/anura-logo-thumbnail.svg'
    );
    expect(
      branding.replaceDashboardInstallationName('Welcome to Chatwoot')
    ).toBe('Welcome to Anura Connect');
    expect(globalConfig.value.installationName).toBe('Chatwoot');
    expect(globalConfigGetters.isAChatwootInstance(globalConfig.value)).toBe(
      true
    );
    expect(
      globalConfigGetters.isACustomBrandedInstance(globalConfig.value)
    ).toBe(false);
  });

  it('preserves a custom installation name and its configured logos', () => {
    globalConfig.value = {
      installationName: 'Acme',
      logo: '/acme.svg',
      logoDark: '/acme-dark.svg',
      logoThumbnail: '/acme-icon.svg',
    };

    const branding = useDashboardBranding();
    expect(branding.installationDisplayName.value).toBe('Acme');
    expect(branding.logo.value).toBe('/acme.svg');
    expect(branding.logoDark.value).toBe('/acme-dark.svg');
    expect(branding.logoThumbnail.value).toBe('/acme-icon.svg');
    expect(
      branding.replaceDashboardInstallationName('Welcome to Chatwoot')
    ).toBe('Welcome to Acme');
  });

  it('preserves custom or missing logos even with the default installation name', () => {
    globalConfig.value.logo = '/custom.svg';
    globalConfig.value.logoDark = null;
    const branding = useDashboardBranding();

    expect(branding.logo.value).toBe('/custom.svg');
    expect(branding.logoDark.value).toBeNull();
    expect(branding.logoThumbnail.value).toBe(
      '/brand-assets/anura-logo-thumbnail.svg'
    );
  });

  it('keeps the original logos for a custom name and reacts to configuration changes', () => {
    const branding = useDashboardBranding();
    globalConfig.value.installationName = 'Acme';

    expect(branding.installationDisplayName.value).toBe('Acme');
    expect(branding.logo.value).toBe('/brand-assets/logo.svg');
    expect(branding.logoThumbnail.value).toBe(
      '/brand-assets/logo_thumbnail.svg'
    );
  });
});
