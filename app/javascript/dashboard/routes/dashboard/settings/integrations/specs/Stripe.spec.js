import { mount, flushPromises } from '@vue/test-utils';
import Stripe from '../Stripe.vue';
import StripeAPI from 'dashboard/api/integrations/stripe';
import IntegrationsAPI from 'dashboard/api/integrations';
import messages from 'dashboard/i18n/locale/en/integrations.json';

const mocks = vi.hoisted(() => ({
  commit: vi.fn(),
  enabled: true,
  query: {},
  installationName: undefined,
  captainEnabled: false,
  captainStripeEnabled: false,
}));

vi.mock('@vueuse/core', async importOriginal => {
  const original = await importOriginal();
  const { onUnmounted } = await import('vue');
  return {
    ...original,
    useEventListener: (target, event, listener) => {
      target.addEventListener(event, listener);
      onUnmounted(() => target.removeEventListener(event, listener));
    },
  };
});
vi.mock('vue-router', () => ({ useRoute: () => ({ query: mocks.query }) }));
vi.mock(
  'dashboard/routes/dashboard/settings/components/BaseSettingsHeader.vue',
  () => ({
    default: { template: '<header />' },
  })
);
vi.mock('dashboard/composables/store', async () => {
  const { computed, reactive } = await import('vue');
  return {
    useStore: () => ({ commit: mocks.commit }),
    useFunctionGetter: () => {
      const integration = reactive({ enabled: mocks.enabled });
      mocks.commit.mockImplementation((type, data) => {
        if (type === 'integrations/DELETE_INTEGRATION') {
          Object.assign(integration, data);
        }
      });
      return computed(() => integration);
    },
    useMapGetter: () =>
      computed(() => ({ installationName: mocks.installationName })),
  };
});
vi.mock('dashboard/composables/useCaptain', () => ({
  useCaptain: () => ({ captainEnabled: { value: mocks.captainEnabled } }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    isCloudFeatureEnabled: () => mocks.captainStripeEnabled,
  }),
}));
vi.mock('dashboard/api/integrations/stripe', () => ({
  default: { get: vi.fn(), connect: vi.fn(), disconnect: vi.fn() },
}));
vi.mock('dashboard/api/integrations', () => ({
  default: { get: vi.fn() },
}));

describe('Stripe integration settings', () => {
  let wrapper;
  const global = {
    stubs: {
      SettingsLayout: {
        template: '<div><slot name="header"/><slot name="body"/></div>',
      },
      BaseSettingsHeader: true,
      Dialog: {
        template:
          '<button data-test="confirm-disconnect" @click="$emit(\'confirm\')" />',
        methods: { open() {}, close() {} },
      },
    },
  };

  beforeEach(() => {
    mocks.enabled = true;
    mocks.query = {};
    mocks.installationName = undefined;
    mocks.captainEnabled = false;
    mocks.captainStripeEnabled = false;
    IntegrationsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 'stripe', enabled: true }] },
    });
    StripeAPI.get.mockResolvedValue({
      data: {
        account_id: 'acct_test',
        connected_at: '2026-09-10T00:00:00Z',
        mode: 'sandbox',
      },
    });
  });
  afterEach(() => wrapper?.unmount());

  it.each(['Acme Support', undefined])(
    'uses installation branding in disconnect copy: %s',
    async installationName => {
      mocks.installationName = installationName;
      wrapper = mount(Stripe, {
        global: {
          ...global,
          mocks: {
            $t: key => messages.STRIPE_INTEGRATION[key.split('.')[1]] || key,
          },
        },
      });
      await flushPromises();
      const brand = installationName || 'Chatwoot';
      expect(wrapper.get('button').text()).toBe(`Disconnect from ${brand}`);
      expect(wrapper.text()).toContain(
        `Disconnecting removes the saved credentials from ${brand}.`
      );
      if (installationName) expect(wrapper.text()).not.toContain('Chatwoot');
    }
  );

  it('shows connected account details and a sandbox dashboard link', async () => {
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(mocks.commit).toHaveBeenCalledWith('integrations/SET_INTEGRATIONS', [
      { id: 'stripe', enabled: true },
    ]);
    expect(wrapper.text()).toContain('acct_test');
    expect(wrapper.text()).toContain('STRIPE_INTEGRATION.CONNECTED');
    expect(wrapper.get('a').attributes('href')).toBe(
      'https://dashboard.stripe.com/acct_test/test/dashboard'
    );
    expect(wrapper.get('a').attributes('rel')).toBe('noopener noreferrer');
  });

  it('does not request account details when disconnected', async () => {
    mocks.enabled = false;
    IntegrationsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 'stripe', enabled: false }] },
    });
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(StripeAPI.get).not.toHaveBeenCalled();
    expect(wrapper.get('button').text()).toContain(
      'STRIPE_INTEGRATION.CONNECT'
    );
    expect(wrapper.find('a').exists()).toBe(false);
  });

  it('allows disconnecting an unavailable integration without showing Connect', async () => {
    mocks.enabled = false;
    IntegrationsAPI.get.mockResolvedValueOnce({
      data: { payload: [{ id: 'stripe', enabled: false, cleanup_only: true }] },
    });
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(wrapper.text()).toContain('STRIPE_INTEGRATION.UNAVAILABLE');
    expect(wrapper.get('button').text()).toContain(
      'STRIPE_INTEGRATION.DISCONNECT'
    );
    IntegrationsAPI.get.mockResolvedValueOnce({ data: { payload: [] } });
    await wrapper.get('button').trigger('click');
    expect(StripeAPI.disconnect).not.toHaveBeenCalled();
    await wrapper.get('[data-test="confirm-disconnect"]').trigger('click');
    await flushPromises();
    expect(StripeAPI.disconnect).toHaveBeenCalled();
    expect(wrapper.find('button').exists()).toBe(false);
  });

  it('shows live mode and links to the live dashboard', async () => {
    StripeAPI.get.mockResolvedValue({
      data: {
        account_id: 'acct_live',
        connected_at: '2026-09-10T00:00:00Z',
        mode: 'live',
      },
    });
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(wrapper.text()).toContain('STRIPE_INTEGRATION.LIVE');
    expect(wrapper.text()).not.toContain('STRIPE_INTEGRATION.SANDBOX');
    expect(wrapper.get('a').attributes('href')).toBe(
      'https://dashboard.stripe.com/acct_live/dashboard'
    );
  });

  it('shows a safe error if account details cannot load', async () => {
    StripeAPI.get.mockRejectedValue(new Error('private provider details'));
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(wrapper.get('[role="alert"]').text()).toContain(
      'STRIPE_INTEGRATION.ERROR'
    );
    expect(wrapper.text()).not.toContain('private provider details');
  });

  it('shows a failed OAuth callback error', async () => {
    mocks.query = { error: 'authorization_failed' };
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(wrapper.get('[role="alert"]').exists()).toBe(true);
  });

  it('does not show Connect when the integrations request fails', async () => {
    mocks.enabled = false;
    IntegrationsAPI.get.mockRejectedValue(new Error('request failed'));
    wrapper = mount(Stripe, { global });
    await flushPromises();
    expect(wrapper.get('[role="alert"]').text()).toContain(
      'STRIPE_INTEGRATION.ERROR'
    );
    expect(wrapper.find('button').exists()).toBe(false);
    expect(StripeAPI.get).not.toHaveBeenCalled();
  });

  it('stays disconnected when the refresh after deletion fails', async () => {
    StripeAPI.disconnect.mockResolvedValue({});
    wrapper = mount(Stripe, { global });
    await flushPromises();
    IntegrationsAPI.get.mockRejectedValue(new Error('request failed'));

    await wrapper.get('button').trigger('click');
    await wrapper.get('[data-test="confirm-disconnect"]').trigger('click');
    await flushPromises();

    expect(mocks.commit).toHaveBeenCalledWith(
      'integrations/DELETE_INTEGRATION',
      {
        id: 'stripe',
        enabled: false,
        hooks: [],
      }
    );
    expect(wrapper.text()).not.toContain('acct_test');
    expect(wrapper.text()).not.toContain('STRIPE_INTEGRATION.CONNECTED');
    expect(wrapper.get('button').text()).toBe('STRIPE_INTEGRATION.CONNECT');
    expect(wrapper.find('a').exists()).toBe(false);
    expect(wrapper.get('[role="alert"]').exists()).toBe(true);
  });

  it('keeps the connected account visible when disconnect fails', async () => {
    StripeAPI.disconnect.mockRejectedValue(new Error('request failed'));
    wrapper = mount(Stripe, { global });
    await flushPromises();
    await wrapper.get('button').trigger('click');
    await wrapper.get('[data-test="confirm-disconnect"]').trigger('click');
    await flushPromises();
    expect(StripeAPI.disconnect).toHaveBeenCalledOnce();
    expect(mocks.commit).not.toHaveBeenCalledWith(
      'integrations/DELETE_INTEGRATION',
      expect.anything()
    );
    expect(wrapper.text()).toContain('acct_test');
    expect(wrapper.get('[role="alert"]').exists()).toBe(true);
  });

  it.each(['list', 'details', 'error'])(
    'ignores an older focus refresh after disconnect: %s',
    async stage => {
      wrapper = mount(Stripe, { global });
      await flushPromises();
      let resolveRefresh;
      let rejectRefresh;
      const pending = new Promise((resolve, reject) => {
        resolveRefresh = resolve;
        rejectRefresh = reject;
      });
      if (stage === 'list') {
        IntegrationsAPI.get.mockReturnValueOnce(pending);
      } else {
        StripeAPI.get.mockReturnValueOnce(pending);
      }
      await wrapper.vm.$nextTick();
      window.dispatchEvent(new Event('focus'));
      await flushPromises();

      expect(IntegrationsAPI.get).toHaveBeenCalledTimes(2);
      StripeAPI.disconnect.mockResolvedValue({});
      IntegrationsAPI.get.mockResolvedValue({
        data: { payload: [{ id: 'stripe', enabled: false }] },
      });
      await wrapper.get('button').trigger('click');
      await wrapper.get('[data-test="confirm-disconnect"]').trigger('click');
      await flushPromises();
      mocks.commit.mockClear();

      if (stage === 'error') {
        rejectRefresh(new Error('outdated request failed'));
      } else {
        resolveRefresh({
          data:
            stage === 'list'
              ? { payload: [{ id: 'stripe', enabled: true }] }
              : { account_id: 'acct_test', mode: 'sandbox' },
        });
      }
      await flushPromises();
      expect(mocks.commit).not.toHaveBeenCalled();
      expect(wrapper.text()).not.toContain('acct_test');
      expect(wrapper.get('button').text()).toBe('STRIPE_INTEGRATION.CONNECT');
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    }
  );

  it('remounts Captain settings when the Stripe connection changes on focus', async () => {
    mocks.captainEnabled = true;
    mocks.captainStripeEnabled = true;
    let mounts = 0;

    wrapper = mount(Stripe, {
      global: {
        ...global,
        stubs: {
          ...global.stubs,
          StripeCaptainSettings: {
            mounted() {
              mounts += 1;
            },
            template: '<div class="captain-settings-stub" />',
          },
        },
      },
    });
    await flushPromises();
    expect(mounts).toBe(1);

    StripeAPI.get.mockResolvedValueOnce({
      data: {
        account_id: 'acct_live',
        connected_at: '2026-09-11T00:00:00Z',
        mode: 'live',
      },
    });
    window.dispatchEvent(new Event('focus'));
    await flushPromises();

    expect(mounts).toBe(2);
  });

  it('hides Captain controls and sidebar status in cleanup_only mode on cold load and focus transition', async () => {
    mocks.captainEnabled = true;
    mocks.captainStripeEnabled = true;
    let mounts = 0;
    const stubbedGlobal = {
      ...global,
      stubs: {
        ...global.stubs,
        StripeCaptainSettings: {
          mounted() {
            mounts += 1;
          },
          template: '<div class="captain-settings-stub" />',
        },
      },
    };

    IntegrationsAPI.get.mockResolvedValueOnce({
      data: { payload: [{ id: 'stripe', enabled: false, cleanup_only: true }] },
    });
    wrapper = mount(Stripe, { global: stubbedGlobal });
    await flushPromises();

    expect(wrapper.text()).toContain('STRIPE_INTEGRATION.UNAVAILABLE');
    expect(wrapper.text()).not.toContain(
      'STRIPE_INTEGRATION.SIDEBAR.BILLING_CARD.VISIBLE'
    );
    expect(wrapper.find('.captain-settings-stub').exists()).toBe(false);
    expect(wrapper.get('button').text()).toContain(
      'STRIPE_INTEGRATION.DISCONNECT'
    );
    expect(mounts).toBe(0);
    wrapper.unmount();

    IntegrationsAPI.get.mockResolvedValueOnce({
      data: { payload: [{ id: 'stripe', enabled: true }] },
    });
    wrapper = mount(Stripe, { global: stubbedGlobal });
    await flushPromises();
    expect(wrapper.find('.captain-settings-stub').exists()).toBe(true);
    expect(mounts).toBe(1);

    IntegrationsAPI.get.mockResolvedValueOnce({
      data: { payload: [{ id: 'stripe', enabled: false, cleanup_only: true }] },
    });
    window.dispatchEvent(new Event('focus'));
    await flushPromises();

    expect(wrapper.text()).toContain('STRIPE_INTEGRATION.UNAVAILABLE');
    expect(wrapper.text()).not.toContain(
      'STRIPE_INTEGRATION.SIDEBAR.BILLING_CARD.VISIBLE'
    );
    expect(wrapper.find('.captain-settings-stub').exists()).toBe(false);
    expect(mounts).toBe(1);
  });
});
