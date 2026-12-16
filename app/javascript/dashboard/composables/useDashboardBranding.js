import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useBranding } from 'shared/composables/useBranding';

const DEFAULT_INSTALLATION_NAME = 'Chatwoot';
const ANURA_INSTALLATION_NAME = 'Anura Connect';

const LOGOS = {
  logo: ['/brand-assets/logo.svg', '/brand-assets/anura-logo.svg'],
  logoDark: [
    '/brand-assets/logo_dark.svg',
    '/brand-assets/anura-logo-dark.svg',
  ],
  logoThumbnail: [
    '/brand-assets/logo_thumbnail.svg',
    '/brand-assets/anura-logo-thumbnail.svg',
  ],
};

export function useDashboardBranding() {
  const globalConfig = useMapGetter('globalConfig/get');
  const { replaceInstallationName } = useBranding();

  const isDefaultInstallation = computed(
    () => globalConfig.value?.installationName === DEFAULT_INSTALLATION_NAME
  );
  const installationDisplayName = computed(() =>
    isDefaultInstallation.value
      ? ANURA_INSTALLATION_NAME
      : globalConfig.value?.installationName
  );

  const displayLogo = key =>
    computed(() => {
      const logo = globalConfig.value?.[key];
      const [defaultLogo, anuraLogo] = LOGOS[key];
      return isDefaultInstallation.value && logo === defaultLogo
        ? anuraLogo
        : logo;
    });

  const replaceDashboardInstallationName = text => {
    if (!isDefaultInstallation.value || !text) {
      return replaceInstallationName(text);
    }

    return text.replace(/chatwoot/gi, ANURA_INSTALLATION_NAME);
  };

  return {
    installationDisplayName,
    logo: displayLogo('logo'),
    logoDark: displayLogo('logoDark'),
    logoThumbnail: displayLogo('logoThumbnail'),
    replaceDashboardInstallationName,
  };
}
