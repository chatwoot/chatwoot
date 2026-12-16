import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import AccountDetails from '../Index.vue';

const mocks = vi.hoisted(() => ({
  finishOnboarding: vi.fn(),
  dispatch: vi.fn(),
  push: vi.fn(),
  source: '',
  details: '',
}));

// Keep VueUse's toggle on the mounted component's Vue runtime in Vitest.
vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useToggle(initial) {
    const value = ref(initial);
    return [
      value,
      (next = !value.value) => {
        value.value = next;
      },
    ];
  },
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

enableAutoUnmount(afterEach);

const mountForm = () =>
  mount(AccountDetails, {
    attachTo: document.body,
    global: {
      stubs: {
        teleport: true,
        NextButton: false,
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

const choose = async (wrapper, field, label) => {
  await wrapper
    .get(`button[aria-label^="ONBOARDING_NEXT.FIELDS.${field}:"]`)
    .trigger('click');
  const option = wrapper
    .get('[data-dropdown-menu]')
    .findAll('button')
    .find(button => button.text() === label);
  expect(option).toBeDefined();
  await option.trigger('click');
};

const detailInput = wrapper =>
  wrapper.find(
    'input[placeholder="ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_PLACEHOLDER"]'
  );

describe('Account details referral source', () => {
  beforeEach(() => {
    mocks.source = '';
    mocks.details = '';
  });

  it('submits values selected through every styled onboarding menu', async () => {
    const wrapper = mountForm();
    await choose(wrapper, 'YOUR_ROLE', 'Founder/CEO');
    await choose(wrapper, 'LANGUAGE', 'French');
    await choose(wrapper, 'TIMEZONE', 'America/New York');
    await choose(wrapper, 'INDUSTRY', 'Technology');
    await choose(wrapper, 'COMPANY_SIZE', '11 - 50');
    await choose(wrapper, 'REFERRAL_SOURCE', 'ChatGPT');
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
    await choose(wrapper, 'REFERRAL_SOURCE', 'Other');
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
      const labels = {
        chatgpt: 'ChatGPT',
        claude: 'Claude',
        ai_assistant: 'ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_AI_ASSISTANT',
      };
      await choose(wrapper, 'REFERRAL_SOURCE', labels[source]);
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
