import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import Questions from '../Questions.vue';

const mocks = vi.hoisted(() => ({
  finishOnboarding: vi.fn(),
  dispatch: vi.fn(),
  push: vi.fn(),
}));

vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    finishOnboarding: mocks.finishOnboarding,
  }),
}));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));

describe('Onboarding questions', () => {
  const selectAnswer = (wrapper, value) =>
    wrapper.get(`input[value="${value}"]`).setValue();

  it('saves one answer per question and enters the dashboard', async () => {
    const wrapper = mount(Questions);
    await selectAnswer(wrapper, 'another_platform');
    await selectAnswer(wrapper, 'multiple_tools');
    await selectAnswer(wrapper, 'no_missed_messages');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(mocks.finishOnboarding).toHaveBeenCalledWith({
      onboarding_step: 'questions',
      onboarding_conversation_management: 'multiple_tools',
      onboarding_goal: 'no_missed_messages',
    });
    expect(mocks.dispatch).toHaveBeenCalledWith('setUser');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'home',
      params: { accountId: 1 },
    });
  });

  it.each([null, 'respond_faster'])(
    'allows unanswered questions (%s)',
    async goal => {
      const wrapper = mount(Questions);
      if (goal) await selectAnswer(wrapper, goal);
      await wrapper.get('form').trigger('submit');
      await flushPromises();

      expect(mocks.finishOnboarding).toHaveBeenCalledWith({
        onboarding_step: 'questions',
        ...(goal ? { onboarding_goal: goal } : {}),
      });
      expect(mocks.push).toHaveBeenCalled();
    }
  );

  it('discards selections when skipping', async () => {
    const wrapper = mount(Questions);
    await selectAnswer(wrapper, 'another_platform');
    await wrapper.get('button[type="button"]').trigger('click');
    await flushPromises();

    expect(mocks.finishOnboarding).toHaveBeenCalledWith({
      onboarding_step: 'questions',
    });
    expect(mocks.push).toHaveBeenCalled();
  });

  it('keeps answers after a failure and allows retrying', async () => {
    mocks.finishOnboarding.mockRejectedValueOnce(new Error('Request failed'));
    const wrapper = mount(Questions);
    await selectAnswer(wrapper, 'another_platform');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('ONBOARDING_QUESTIONS.ERROR');
    expect(mocks.push).not.toHaveBeenCalled();
    expect(wrapper.get('input[value="another_platform"]').element.checked).toBe(
      true
    );
    await wrapper.get('form').trigger('submit');
    await flushPromises();
    expect(mocks.push).toHaveBeenCalled();
  });
});
