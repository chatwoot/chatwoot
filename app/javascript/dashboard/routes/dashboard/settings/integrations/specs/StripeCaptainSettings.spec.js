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

vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => ({ dispatch: vi.fn() }),
    useMapGetter: () => computed(() => []),
  };
});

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
      tool: { id: 'stripe_invoice_list', enabled: false },
    });
    expect(switches[3].attributes('aria-checked')).toBe('false');
  });

  it('sends a single-tool delta when toggling a billing tool so concurrent edits are preserved', async () => {
    await mountComponent({
      enabled: true,
      disabled_tools: [],
      refund_limits: {
        max_amounts: { usd: 5000 },
        max_payment_age_days: 30,
        max_refunds: 2,
        refund_period_days: 30,
      },
      policy_revision: 'rev-1',
    });

    const switches = wrapper.findAll('[role="switch"]');
    expect(switches[5].attributes('aria-checked')).toBe('true');

    // Simulate another admin having disabled Payments and Refunds before this toggle
    CaptainStripeSettingsAPI.update.mockResolvedValueOnce({
      data: {
        enabled: true,
        disabled_tools: ['stripe_payment_list', 'stripe_invoice_list'],
        refund_limits: null,
        policy_revision: 'rev-2',
      },
    });

    await switches[3].trigger('click');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.update).toHaveBeenCalledWith({
      tool: { id: 'stripe_invoice_list', enabled: false },
    });
    expect(switches[2].attributes('aria-checked')).toBe('false');
    expect(switches[3].attributes('aria-checked')).toBe('false');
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
      tool: { id: 'stripe_invoice_list', enabled: true },
    });
    expect(switches[3].attributes('aria-checked')).toBe('true');
  });

  it('sends edit action and revision when editing limits and reloads settings on 409 conflict', async () => {
    const initialLimits = {
      max_amounts: { usd: 5000 },
      max_payment_age_days: 30,
      max_refunds: 2,
      refund_period_days: 30,
    };
    const dialogOpen = vi.fn();
    const dialogClose = vi.fn();
    CaptainStripeSettingsAPI.get.mockResolvedValue({
      data: {
        enabled: true,
        disabled_tools: [],
        refund_limits: initialLimits,
        policy_revision: 'rev-open',
      },
    });
    wrapper = mount(StripeCaptainSettings, {
      global: {
        stubs: {
          StripeRefundLimitsDialog: {
            name: 'StripeRefundLimitsDialog',
            template: '<div class="dialog-stub" />',
            emits: ['save'],
            methods: {
              open: dialogOpen,
              close: dialogClose,
            },
          },
        },
      },
    });
    await flushPromises();

    const editButton = wrapper
      .findAll('button')
      .find(btn =>
        btn.text().includes('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.EDIT_LIMITS')
      );
    await editButton.trigger('click');
    expect(dialogOpen).toHaveBeenCalledWith(initialLimits);

    CaptainStripeSettingsAPI.update.mockRejectedValueOnce({
      response: {
        status: 409,
        data: {
          error: 'Refunds were disabled in another session.',
          settings: {
            enabled: true,
            disabled_tools: [],
            refund_limits: null,
            policy_revision: 'rev-disabled',
          },
        },
      },
    });

    const updatedLimits = { ...initialLimits, max_payment_age_days: 14 };
    await wrapper
      .findComponent({ name: 'StripeRefundLimitsDialog' })
      .vm.$emit('save', updatedLimits);
    await flushPromises();

    expect(CaptainStripeSettingsAPI.update).toHaveBeenCalledWith({
      refund_limits: updatedLimits,
      refund_limits_action: 'edit',
      expected_revision: 'rev-open',
    });
    expect(dialogClose).toHaveBeenCalledOnce();
    expect(mocks.alert).toHaveBeenCalledWith(
      'STRIPE_INTEGRATION.CAPTAIN.API.CONFLICT'
    );
    const switches = wrapper.findAll('[role="switch"]');
    expect(switches[5].attributes('aria-checked')).toBe('false');
  });

  it('sends expected connection identity on every write and emits conflict when Stripe was replaced', async () => {
    await mountComponent({
      enabled: false,
      disabled_tools: [],
      refund_limits: null,
      policy_revision: 'rev-sandbox',
      hook_id: 42,
      stripe_account_id: 'acct_sandbox',
      mode: 'sandbox',
    });

    CaptainStripeSettingsAPI.update.mockRejectedValueOnce({
      response: {
        status: 409,
        data: {
          error: 'Stripe connection changed in another session.',
          settings: {
            enabled: false,
            disabled_tools: [],
            refund_limits: null,
            policy_revision: 'rev-new',
            hook_id: 99,
            stripe_account_id: 'acct_new',
            mode: 'sandbox',
          },
        },
      },
    });

    const switches = wrapper.findAll('[role="switch"]');
    await switches[0].trigger('click');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.update).toHaveBeenCalledWith({
      enabled: true,
      expected_hook_id: 42,
      expected_stripe_account_id: 'acct_sandbox',
      expected_mode: 'sandbox',
    });
    expect(wrapper.emitted('conflict')).toHaveLength(1);
    expect(switches[0].attributes('aria-checked')).toBe('false');
    expect(mocks.alert).toHaveBeenCalledWith(
      'STRIPE_INTEGRATION.CAPTAIN.API.CONFLICT'
    );
  });

  it('passes connection identity to assistant access and reloads on assistant conflict', async () => {
    await mountComponent({
      enabled: true,
      disabled_tools: [],
      refund_limits: null,
      policy_revision: 'rev-1',
      hook_id: 42,
      stripe_account_id: 'acct_sandbox',
      mode: 'sandbox',
      assistants: [
        {
          id: 7,
          name: 'Billing bot',
          inboxes: [],
          access: 'default',
          refund_limits: null,
          policy_revision: 'rev-assistant',
        },
      ],
    });

    const assistantAccess = wrapper.findComponent({
      name: 'StripeAssistantAccess',
    });
    expect(assistantAccess.exists()).toBe(true);
    expect(assistantAccess.props('expectedConnection')).toEqual({
      expected_hook_id: 42,
      expected_stripe_account_id: 'acct_sandbox',
      expected_mode: 'sandbox',
    });

    assistantAccess.vm.$emit('conflict', {
      enabled: false,
      disabled_tools: [],
      refund_limits: null,
      policy_revision: 'rev-2',
      hook_id: 99,
      stripe_account_id: 'acct_new',
      mode: 'sandbox',
      assistants: [],
    });
    await flushPromises();

    expect(wrapper.emitted('conflict')).toHaveLength(1);
    expect(mocks.alert).toHaveBeenCalledWith(
      'STRIPE_INTEGRATION.CAPTAIN.API.CONFLICT'
    );
  });
});
