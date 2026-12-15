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
  useConfig: () => ({ enabledLanguages: [] }),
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
        FilterSelect: {
          props: ['modelValue', 'options'],
          emits: ['update:modelValue'],
          template: `<select :value="modelValue" data-testid="source" @change="$emit('update:modelValue', $event.target.value)">
          <option value="" />
          <option v-for="option in options" :key="option.value" :value="option.value">{{ option.label }}</option>
        </select>`,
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

  it('reveals an optional field for Other and saves trimmed text', async () => {
    const wrapper = mountForm();
    expect(detailInput(wrapper).exists()).toBe(false);
    await wrapper.get('[data-testid="source"]').setValue('other');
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

  it('does not submit hidden Other details after selecting AI assistant', async () => {
    mocks.source = 'other';
    mocks.details = 'A previous answer';
    const wrapper = mountForm();
    await wrapper.get('[data-testid="source"]').setValue('ai_assistant');
    expect(detailInput(wrapper).exists()).toBe(false);
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(mocks.finishOnboarding).toHaveBeenCalledWith(
      expect.objectContaining({
        referral_source: 'ai_assistant',
        referral_source_details: null,
      })
    );
  });
});
