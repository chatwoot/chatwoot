import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import AccountDetails from '../Index.vue';

const mocks = vi.hoisted(() => ({
  finishOnboarding: vi.fn(),
  dispatch: vi.fn(),
  push: vi.fn(),
  source: '',
  details: '',
}));

vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
  useTrack: vi.fn(),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
  useMapGetter: key =>
    ref(
      key === 'getCurrentUser'
        ? { name: 'Test Admin', email: 'admin@example.test' }
        : false
    ),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    currentAccount: ref({ name: 'Acme', custom_attributes: {} }),
    finishOnboarding: mocks.finishOnboarding,
  }),
}));
vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({
    enabledLanguages: [
      { iso_639_1_code: 'en', name: 'English' },
      { iso_639_1_code: 'fr', name: 'French' },
    ],
  }),
}));
vi.mock('../account-details/useAccountEnrichment', () => ({
  useAccountEnrichment: fields => {
    fields.website.value = 'example.com';
    fields.locale.value = 'en';
    fields.referralSource.value = mocks.source;
    fields.referralSourceDetails.value = mocks.details;
    return { isEnriching: ref(false), getChangedFields: () => [] };
  },
}));

const mountForm = () =>
  mount(AccountDetails, {
    global: {
      directives: { tooltip: {} },
      stubs: {
        Avatar: true,
        Icon: true,
        Spinner: true,
        OnboardingLayout: { template: '<div><slot /></div>' },
        OnboardingSection: {
          template: '<div><slot /><slot name="bare" /></div>',
        },
      },
    },
  });

const detailInput = wrapper =>
  wrapper.find(
    'input[placeholder="ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_PLACEHOLDER"]'
  );

describe('Account details referral source', () => {
  beforeEach(() => {
    mocks.source = '';
    mocks.details = '';
  });

  it('submits values selected through every native onboarding control', async () => {
    const wrapper = mountForm();
    const choose = (field, value) =>
      wrapper
        .get(`select[aria-label="ONBOARDING_NEXT.FIELDS.${field}"]`)
        .setValue(value);
    await choose('YOUR_ROLE', 'founder');
    await choose('LANGUAGE', 'fr');
    await choose('TIMEZONE', 'America/New_York');
    await choose('INDUSTRY', 'Technology');
    await choose('COMPANY_SIZE', '11-50');
    await choose('REFERRAL_SOURCE', 'chatgpt');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(mocks.finishOnboarding).toHaveBeenCalledWith(
      expect.objectContaining({
        user_role: 'founder',
        locale: 'fr',
        timezone: 'America/New_York',
        industry: 'Technology',
        company_size: '11-50',
        referral_source: 'chatgpt',
      })
    );
  });

  it('reveals an optional field for Other and saves trimmed text', async () => {
    const wrapper = mountForm();
    expect(detailInput(wrapper).exists()).toBe(false);
    await wrapper
      .get('select[aria-label="ONBOARDING_NEXT.FIELDS.REFERRAL_SOURCE"]')
      .setValue('other');
    expect(detailInput(wrapper).attributes('required')).toBeUndefined();
    await detailInput(wrapper).setValue('  A community meetup  ');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(mocks.finishOnboarding).toHaveBeenCalledWith(
      expect.objectContaining({
        referral_source: 'other',
        referral_source_details: 'A community meetup',
        onboarding_step: 'account_details',
      })
    );
  });

  it('allows Other without an explanation', async () => {
    mocks.source = 'other';
    const wrapper = mountForm();
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(mocks.finishOnboarding).toHaveBeenCalledWith(
      expect.objectContaining({
        referral_source: 'other',
        referral_source_details: null,
      })
    );
  });

  it.each(['chatgpt', 'claude', 'ai_assistant'])(
    'saves %s separately and does not submit hidden Other details',
    async source => {
      mocks.source = 'other';
      mocks.details = 'A previous answer';
      const wrapper = mountForm();
      await wrapper
        .get('select[aria-label="ONBOARDING_NEXT.FIELDS.REFERRAL_SOURCE"]')
        .setValue(source);
      expect(detailInput(wrapper).exists()).toBe(false);
      await wrapper.get('form').trigger('submit');
      await flushPromises();

      expect(mocks.finishOnboarding).toHaveBeenCalledWith(
        expect.objectContaining({
          referral_source: source,
          referral_source_details: null,
        })
      );
    }
  );
});
