import { mount, flushPromises } from '@vue/test-utils';
import StripeAssistantAccess from '../StripeAssistantAccess.vue';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  openDialog: vi.fn(),
  closeDialog: vi.fn(),
  dispatch: vi.fn(),
  assistantRecords: [],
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
    useStore: () => ({ dispatch: mocks.dispatch }),
    useMapGetter: () => computed(() => mocks.assistantRecords),
  };
});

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
    policy_revision: 'rev-default',
  },
  {
    id: 8,
    name: 'Sales bot',
    inboxes: [],
    access: 'custom',
    refund_limits: limits,
    policy_revision: 'rev-custom',
  },
];

const expectedConnection = {
  expected_hook_id: 42,
  expected_stripe_account_id: 'acct_sandbox',
  expected_mode: 'sandbox',
};

const AccessSelect = {
  name: 'FilterSelect',
  props: ['modelValue', 'options'],
  emits: ['update:modelValue'],
  template: `
    <select
      :value="modelValue"
      @change="$emit('update:modelValue', $event.target.value)"
    >
      <option v-for="option in options" :key="option.value" :value="option.value">
        {{ option.label }}
      </option>
    </select>
  `,
};

const AssistantAvatar = {
  name: 'Avatar',
  props: ['src', 'name'],
  template: '<span data-test="avatar" :data-src="src" />',
};

describe('StripeAssistantAccess', () => {
  let wrapper;

  const mountComponent = (props = {}) => {
    wrapper = mount(StripeAssistantAccess, {
      props: {
        assistants,
        defaultRefundLimits: null,
        expectedConnection,
        ...props,
      },
      global: {
        stubs: {
          FilterSelect: AccessSelect,
          Avatar: AssistantAvatar,
          StripeRefundLimitsDialog: {
            props: ['title'],
            emits: ['save', 'close'],
            template: '<div data-test="limits-dialog">{{ title }}</div>',
            methods: { open: mocks.openDialog, close: mocks.closeDialog },
          },
        },
      },
    });
  };

  const savedChoices = () =>
    wrapper
      .findAllComponents(AccessSelect)
      .map(select => select.props('modelValue'));

  afterEach(() => {
    wrapper?.unmount();
    mocks.assistantRecords = [];
    vi.clearAllMocks();
  });

  it('shows customized assistants first, then the ones on the account defaults', () => {
    mocks.assistantRecords = [
      { id: 8, avatar_url: 'https://example.test/sales-bot.png' },
    ];
    mountComponent();

    expect(wrapper.text()).toContain('Billing bot');
    expect(wrapper.text()).toContain('Website');
    expect(wrapper.text()).toContain(
      'STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NO_INBOXES'
    );
    expect(savedChoices()).toEqual(['custom', 'default']);
    expect(wrapper.findAll('button')).toHaveLength(1);
    expect(
      wrapper
        .findAll('[data-test="avatar"]')
        .map(avatar => avatar.attributes('data-src'))
    ).toEqual(['https://example.test/sales-bot.png', '']);
    expect(mocks.dispatch).not.toHaveBeenCalled();
  });

  it('loads the assistants when their avatars are not in the store yet', () => {
    mountComponent();

    expect(mocks.dispatch).toHaveBeenCalledWith('captainAssistants/get');
  });

  it('saves a choice that needs no limits right away with connection identity', async () => {
    CaptainStripeSettingsAPI.updateAssistant.mockResolvedValue({ data: {} });
    mountComponent();

    await wrapper.findAll('select')[1].setValue('billing_only');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.updateAssistant).toHaveBeenCalledWith(7, {
      access: 'billing_only',
      expected_hook_id: 42,
      expected_stripe_account_id: 'acct_sandbox',
      expected_mode: 'sandbox',
    });
    expect(wrapper.emitted('saved')).toHaveLength(1);
  });

  it('opens the limits dialog for that assistant when custom limits is chosen, without saving', async () => {
    mountComponent();

    await wrapper.findAll('select')[1].setValue('custom');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.updateAssistant).not.toHaveBeenCalled();
    expect(mocks.openDialog).toHaveBeenLastCalledWith(null);
    expect(wrapper.get('[data-test="limits-dialog"]').text()).toBe(
      'STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.LIMITS_TITLE'
    );

    await wrapper.get('button').trigger('click');
    expect(mocks.openDialog).toHaveBeenLastCalledWith(limits);
  });

  it('sends expected_revision when editing existing custom limits and emits conflict on 409', async () => {
    const conflictSettings = { enabled: true, assistants };
    CaptainStripeSettingsAPI.updateAssistant.mockRejectedValueOnce({
      response: {
        status: 409,
        data: { error: 'Changed elsewhere', settings: conflictSettings },
      },
    });
    mountComponent();

    await wrapper.findAll('button')[0].trigger('click');
    const updatedLimits = { ...limits, max_payment_age_days: 14 };
    wrapper
      .findComponent('[data-test="limits-dialog"]')
      .vm.$emit('save', updatedLimits);
    await flushPromises();

    expect(CaptainStripeSettingsAPI.updateAssistant).toHaveBeenCalledWith(8, {
      access: 'custom',
      refund_limits: updatedLimits,
      expected_revision: 'rev-custom',
      expected_hook_id: 42,
      expected_stripe_account_id: 'acct_sandbox',
      expected_mode: 'sandbox',
    });
    expect(mocks.closeDialog).toHaveBeenCalledOnce();
    expect(wrapper.emitted('conflict')).toEqual([[conflictSettings]]);
  });

  it('keeps the saved choice when the limits dialog is cancelled', async () => {
    mountComponent();

    await wrapper.findAll('select')[1].setValue('custom');
    wrapper.findComponent('[data-test="limits-dialog"]').vm.$emit('close');
    await flushPromises();

    expect(CaptainStripeSettingsAPI.updateAssistant).not.toHaveBeenCalled();
    expect(savedChoices()).toEqual(['custom', 'default']);
    expect(wrapper.get('[data-test="limits-dialog"]').text()).toBe('');
  });

  it('keeps the saved choice when a save fails', async () => {
    CaptainStripeSettingsAPI.updateAssistant.mockRejectedValue(new Error());
    mountComponent();

    await wrapper.findAll('select')[1].setValue('none');
    await flushPromises();

    expect(savedChoices()).toEqual(['custom', 'default']);
    expect(mocks.alert).toHaveBeenCalledWith(
      'STRIPE_INTEGRATION.CAPTAIN.API.ERROR'
    );
  });

  it('filters the list by assistant or inbox name', async () => {
    const manyAssistants = Array.from({ length: 7 }, (_, index) => ({
      id: index + 1,
      name: `Assistant ${index + 1}`,
      inboxes: index === 4 ? [{ id: 9, name: 'Checkout widget' }] : [],
      access: 'default',
      refund_limits: null,
    }));
    mountComponent({ assistants: manyAssistants });

    await wrapper.get('input[type="search"]').setValue('checkout');

    expect(wrapper.findAll('select')).toHaveLength(1);
    expect(wrapper.text()).toContain('Assistant 5');

    await wrapper.get('input[type="search"]').setValue('no such assistant');

    expect(wrapper.findAll('select')).toHaveLength(0);
    expect(wrapper.text()).toContain(
      'STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NO_RESULTS'
    );
  });
});
