import { mount, flushPromises } from '@vue/test-utils';
import StripeCaptainSettings from '../StripeCaptainSettings.vue';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: mocks.alert,
}));

vi.mock('dashboard/api/captain/stripeSettings', () => ({
  default: { get: vi.fn(), update: vi.fn() },
}));

describe('StripeCaptainSettings', () => {
  let wrapper;

  const mountComponent = async settings => {
    CaptainStripeSettingsAPI.get.mockResolvedValue({ data: settings });
    wrapper = mount(StripeCaptainSettings, {
      global: {
        stubs: {
          StripeRefundLimitsDialog: true,
        },
      },
    });
    await flushPromises();
  };

  afterEach(() => {
    wrapper?.unmount();
    vi.clearAllMocks();
  });

  it('hides the per-tool toggles while billing questions are off', async () => {
    await mountComponent({
      enabled: false,
      disabled_tools: [],
      refund_limits: null,
    });

    expect(wrapper.findAll('[role="switch"]')).toHaveLength(2);
    expect(wrapper.text()).not.toContain(
      'STRIPE_INTEGRATION.CAPTAIN.TOOLS.INVOICE_LIST.TITLE'
    );
  });

  it('shows all four read tool toggles enabled by default and saves when one is disabled', async () => {
    await mountComponent({
      enabled: true,
      disabled_tools: [],
      refund_limits: null,
    });

    expect(wrapper.get('details').element.open).toBe(false);
    await wrapper.get('summary').trigger('click');
    expect(wrapper.get('details').element.open).toBe(true);

    // 1 billing toggle + 4 read tool toggles + 1 refunds toggle
    const switches = wrapper.findAll('[role="switch"]');
    expect(switches).toHaveLength(6);
    expect(switches.slice(1, 5).map(s => s.attributes('aria-checked'))).toEqual(
      ['true', 'true', 'true', 'true']
    );

    CaptainStripeSettingsAPI.update.mockResolvedValue({
      data: {
        enabled: true,
        disabled_tools: ['stripe_invoice_list'],
        refund_limits: null,
      },
    });

    // Toggle off the 3rd read tool (stripe_invoice_list)
    await switches[3].trigger('click');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.update).toHaveBeenCalledWith({
      disabled_tools: ['stripe_invoice_list'],
    });
    expect(switches[3].attributes('aria-checked')).toBe('false');
  });

  it('sends only disabled_tools when toggling a billing tool so stale refund limits are never re-submitted', async () => {
    await mountComponent({
      enabled: true,
      disabled_tools: [],
      refund_limits: {
        max_amounts: { usd: 5000 },
        max_payment_age_days: 30,
        max_refunds: 2,
        refund_period_days: 30,
      },
    });

    const switches = wrapper.findAll('[role="switch"]');
    expect(switches[5].attributes('aria-checked')).toBe('true');

    // Simulate another admin having disabled refunds before this toggle
    CaptainStripeSettingsAPI.update.mockResolvedValueOnce({
      data: {
        enabled: true,
        disabled_tools: ['stripe_invoice_list'],
        refund_limits: null,
      },
    });

    await switches[3].trigger('click');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.update).toHaveBeenCalledWith({
      disabled_tools: ['stripe_invoice_list'],
    });
    expect(switches[5].attributes('aria-checked')).toBe('false');
  });

  it('re-enables a disabled tool and rolls back on error', async () => {
    await mountComponent({
      enabled: true,
      disabled_tools: ['stripe_invoice_list'],
      refund_limits: null,
    });

    const switches = wrapper.findAll('[role="switch"]');
    expect(switches[3].attributes('aria-checked')).toBe('false');

    CaptainStripeSettingsAPI.update.mockRejectedValueOnce(new Error('failed'));
    await switches[3].trigger('click');
    await flushPromises();

    expect(switches[3].attributes('aria-checked')).toBe('false');
    expect(mocks.alert).toHaveBeenCalledWith(
      'STRIPE_INTEGRATION.CAPTAIN.API.ERROR'
    );

    CaptainStripeSettingsAPI.update.mockResolvedValueOnce({
      data: {
        enabled: true,
        disabled_tools: [],
        refund_limits: null,
      },
    });
    await switches[3].trigger('click');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.update).toHaveBeenLastCalledWith({
      disabled_tools: [],
    });
    expect(switches[3].attributes('aria-checked')).toBe('true');
  });
});
