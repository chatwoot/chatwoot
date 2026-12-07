import { ref } from 'vue';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { usePolicy } from '../usePolicy';

const currentAccount = ref({});
const enabledFeatures = ref({});

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: ref(1), currentAccount }),
}));
vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({ isEnterprise: true }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key =>
    ({
      'accounts/isFeatureEnabledonAccount': ref(
        (_, flag) => !!enabledFeatures.value[flag]
      ),
      'globalConfig/isOnChatwootCloud': ref(true),
      'globalConfig/isACustomBrandedInstance': ref(false),
    })[key],
}));

describe('Shopify-billed dashboard visibility', () => {
  beforeEach(() => {
    currentAccount.value = { billing_provider: 'shopify' };
    enabledFeatures.value = {};
  });

  it.each([FEATURE_FLAGS.CAPTAIN, FEATURE_FLAGS.SLA, FEATURE_FLAGS.COMPANIES])(
    'follows the enabled flag for %s',
    flag => {
      const { shouldShow } = usePolicy();

      expect(shouldShow(flag)).toBe(false);
      enabledFeatures.value = { [flag]: true };
      expect(shouldShow(flag)).toBe(true);
    }
  );

  it('keeps navigation without a feature flag visible', () => {
    expect(usePolicy().shouldShow()).toBe(true);
  });

  it('keeps paid feature previews for Stripe-billed accounts', () => {
    currentAccount.value = { billing_provider: 'stripe' };

    expect(usePolicy().shouldShow(FEATURE_FLAGS.CAPTAIN)).toBe(true);
    expect(usePolicy().shouldShow(FEATURE_FLAGS.COMPANIES)).toBe(true);
  });
});
