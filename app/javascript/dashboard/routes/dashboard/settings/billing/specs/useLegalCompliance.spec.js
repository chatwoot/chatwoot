import { flushPromises, mount } from '@vue/test-utils';
import { defineComponent, h, KeepAlive, nextTick, ref } from 'vue';

import { useLegalCompliance } from '../composables/useLegalCompliance';

const DPA_SIGNING_URL = 'https://app.hellosign.com/s/example';
const BILLING_HELP = '**Jane Doe** is your point of contact.';

const { getLegalCompliance } = vi.hoisted(() => ({
  getLegalCompliance: vi.fn(),
}));

vi.mock('dashboard/api/enterprise/account', () => ({
  default: { getLegalCompliance },
}));

let state;
const BillingPage = defineComponent({
  setup() {
    state = useLegalCompliance();
    return () => h('div');
  },
});

const mountPage = async () => {
  mount(BillingPage);
  await flushPromises();
};

const mountCachedPage = async () => {
  const billingActive = ref(true);
  mount({
    render: () =>
      h(KeepAlive, () => (billingActive.value ? h(BillingPage) : null)),
  });
  await flushPromises();
  return billingActive;
};

describe('useLegalCompliance', () => {
  beforeEach(() => {
    getLegalCompliance.mockReset();
    getLegalCompliance.mockResolvedValue({
      data: {
        dpa_signing_url: DPA_SIGNING_URL,
        billing_help: BILLING_HELP,
      },
    });
  });

  it('loads the DPA signing link and billing help', async () => {
    await mountPage();

    expect(state.dpaSigningUrl.value).toBe(DPA_SIGNING_URL);
    expect(state.billingHelp.value).toBe(BILLING_HELP);
  });

  it('leaves both empty when the account has none', async () => {
    getLegalCompliance.mockResolvedValue({
      data: { dpa_signing_url: null, billing_help: null },
    });

    await mountPage();

    expect(state.dpaSigningUrl.value).toBe('');
    expect(state.billingHelp.value).toBe('');
  });

  it('leaves both empty when the request fails', async () => {
    getLegalCompliance.mockRejectedValue(new Error('Not found'));

    await mountPage();

    expect(state.dpaSigningUrl.value).toBe('');
    expect(state.billingHelp.value).toBe('');
  });

  it('refreshes when returning to cached Billing', async () => {
    const billingActive = await mountCachedPage();
    expect(getLegalCompliance).toHaveBeenCalledTimes(1);

    billingActive.value = false;
    await nextTick();
    getLegalCompliance.mockResolvedValue({
      data: { dpa_signing_url: null, billing_help: null },
    });
    billingActive.value = true;
    await flushPromises();

    expect(getLegalCompliance).toHaveBeenCalledTimes(2);
    expect(state.dpaSigningUrl.value).toBe('');
    expect(state.billingHelp.value).toBe('');
  });

  it('ignores a response returned after Billing has been left', async () => {
    let resolvePreviousRequest;
    getLegalCompliance.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          resolvePreviousRequest = resolve;
        })
    );
    const billingActive = await mountCachedPage();

    billingActive.value = false;
    await nextTick();
    getLegalCompliance.mockResolvedValue({
      data: { dpa_signing_url: null, billing_help: null },
    });
    billingActive.value = true;
    await flushPromises();
    resolvePreviousRequest({
      data: {
        dpa_signing_url: DPA_SIGNING_URL,
        billing_help: BILLING_HELP,
      },
    });
    await flushPromises();

    expect(state.dpaSigningUrl.value).toBe('');
    expect(state.billingHelp.value).toBe('');
  });
});
