import { mount, flushPromises } from '@vue/test-utils';
import StripeAssistantAccess from '../StripeAssistantAccess.vue';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  openDialog: vi.fn(),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: mocks.alert,
}));

vi.mock('dashboard/api/captain/stripeSettings', () => ({
  default: { updateAssistant: vi.fn() },
}));

const limits = {
  max_amounts: { usd: 2000 },
  max_payment_age_days: 7,
  max_refunds: 1,
  refund_period_days: 30,
};

const assistants = [
  {
    id: 7,
    name: 'Billing bot',
    inboxes: [{ id: 1, name: 'Website' }],
    access: 'default',
    refund_limits: null,
  },
  {
    id: 8,
    name: 'Sales bot',
    inboxes: [],
    access: 'custom',
    refund_limits: limits,
  },
];

describe('StripeAssistantAccess', () => {
  let wrapper;

  const mountComponent = () => {
    wrapper = mount(StripeAssistantAccess, {
      props: { assistants, defaultRefundLimits: null },
      global: {
        stubs: {
          StripeRefundLimitsDialog: {
            template: '<div />',
            methods: { open: mocks.openDialog, close: vi.fn() },
          },
        },
      },
    });
  };

  afterEach(() => {
    wrapper?.unmount();
    vi.clearAllMocks();
  });

  it('shows each assistant with its inboxes and its saved choice', () => {
    mountComponent();

    expect(wrapper.text()).toContain('Billing bot');
    expect(wrapper.text()).toContain('Website');
    expect(wrapper.text()).toContain(
      'STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NO_INBOXES'
    );
    expect(
      wrapper.findAll('select').map(select => select.element.value)
    ).toEqual(['default', 'custom']);
    expect(wrapper.findAll('button')).toHaveLength(1);
  });

  it('saves a choice that needs no limits right away', async () => {
    CaptainStripeSettingsAPI.updateAssistant.mockResolvedValue({ data: {} });
    mountComponent();

    await wrapper.findAll('select')[0].setValue('billing_only');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.updateAssistant).toHaveBeenCalledWith(7, {
      access: 'billing_only',
      refund_limits: undefined,
    });
    expect(wrapper.emitted('saved')).toHaveLength(1);
  });

  it('opens the limits dialog for custom limits and saves nothing until the limits are saved', async () => {
    mountComponent();

    await wrapper.findAll('select')[0].setValue('custom');
    await flushPromises();

    expect(mocks.openDialog).toHaveBeenCalledWith(null);
    expect(CaptainStripeSettingsAPI.updateAssistant).not.toHaveBeenCalled();

    await wrapper.get('button').trigger('click');
    expect(mocks.openDialog).toHaveBeenLastCalledWith(limits);
  });
});
