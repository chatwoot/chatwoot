import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import App from './App.vue';

const route = { params: { accountId: 1 } };
vi.mock('vue-router', () => ({ useRoute: () => route, useRouter: vi.fn() }));

const mountApp = (uiSettings, onPageCreated) =>
  shallowMount(App, {
    global: {
      plugins: [
        createStore({
          getters: {
            'accounts/getAccount': () => () => ({}),
            'accounts/isRTL': () => false,
            getAuthUIFlags: () => ({}),
            getCurrentAccount: () => ({ locale: 'ar' }),
            getUISettings: () => uiSettings,
          },
          // The account is still on its way
          actions: { 'accounts/get': () => new Promise(() => {}) },
        }),
      ],
      mocks: { $route: route },
      stubs: {
        RouterView: {
          template: '<div />',
          created() {
            onPageCreated(this.$i18n.locale);
          },
        },
      },
    },
  });

describe('App', () => {
  beforeEach(() => {
    window.matchMedia = vi.fn().mockReturnValue({ matches: false });
  });

  it.each([
    ['user', { locale: 'fa' }, 'fa'],
    ['account', {}, 'ar'],
  ])('creates the page in the language of the %s', (_, uiSettings, locale) => {
    const onPageCreated = vi.fn();

    mountApp(uiSettings, onPageCreated);

    expect(onPageCreated).toHaveBeenCalledExactlyOnceWith(locale);
  });
});
