import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { useMapGetter, useStoreGetters } from 'dashboard/composables/store';
import OnboardingView from 'dashboard/components/widgets/conversation/OnboardingView.vue';
import Login from './Index.vue';
import Saml from './Saml.vue';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: vi.fn(),
  useStoreGetters: vi.fn(),
}));

vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal()),
  useI18n: () => ({
    t: (key, values) =>
      values ? `${values.name} ${values.installationName}` : key,
  }),
}));

describe('dashboard branding', () => {
  let config;

  beforeEach(() => {
    config = ref({
      installationName: 'Chatwoot',
      logo: '/brand-assets/logo.svg',
      logoDark: '/brand-assets/logo_dark.svg',
    });
    useMapGetter.mockReturnValue(config);
    useStoreGetters.mockReturnValue({
      getCurrentUser: ref({ name: 'Ana' }),
    });
    window.chatwootConfig = {
      allowedLoginMethods: ['email'],
      signupEnabled: 'false',
    };
  });

  const mountView = component =>
    shallowMount(component, {
      global: {
        mocks: {
          $store: { getters: { 'globalConfig/get': config.value } },
          $t: key => (key === 'LOGIN.TITLE' ? 'Welcome to Chatwoot' : key),
        },
        stubs: { RouterLink: true },
      },
    });

  it('shows the default Anura name and logos on login', () => {
    const wrapper = mountView(Login);
    const saml = mountView(Saml);

    expect(wrapper.text()).toContain('Welcome to Anura Connect');
    expect(
      wrapper.findAll('img').map(image => image.attributes('src'))
    ).toEqual([
      '/brand-assets/anura-logo.svg',
      '/brand-assets/anura-logo-dark.svg',
    ]);
    expect(saml.find('img').attributes()).toMatchObject({
      src: '/brand-assets/anura-logo.svg',
      alt: 'Anura Connect',
    });
  });

  it('preserves custom branding on login and SAML', () => {
    config.value = {
      installationName: 'Acme',
      logo: '/acme.svg',
      logoDark: '/acme-dark.svg',
    };

    const login = mountView(Login);
    const saml = mountView(Saml);

    expect(login.text()).toContain('Welcome to Acme');
    expect(login.find('img').attributes('src')).toBe('/acme.svg');
    expect(saml.find('img').attributes('src')).toBe('/acme.svg');
  });

  it('uses the display name in the dashboard welcome', () => {
    const wrapper = mountView(OnboardingView);

    expect(wrapper.text()).toContain('Ana Anura Connect');
  });
});
