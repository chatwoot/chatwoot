<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useBranding } from 'shared/composables/useBranding';
import OnboardingLayout from './shared/OnboardingLayout.vue';
import OnboardingSection from './shared/OnboardingSection.vue';

const { t } = useI18n();
const { replaceInstallationName } = useBranding();
const router = useRouter();
const store = useStore();
const { accountId, finishOnboarding } = useAccount();
const answers = reactive({});
const isSubmitting = ref(false);

const questions = computed(() => [
  {
    key: 'onboarding_conversation_management',
    title: replaceInstallationName(
      t('ONBOARDING_QUESTIONS.CURRENT_SETUP.TITLE')
    ),
    icon: 'i-lucide-messages-square',
    options: [
      {
        value: 'another_platform',
        label: t('ONBOARDING_QUESTIONS.CURRENT_SETUP.OPTIONS.another_platform'),
      },
      {
        value: 'direct_channels',
        label: t('ONBOARDING_QUESTIONS.CURRENT_SETUP.OPTIONS.direct_channels'),
      },
      {
        value: 'multiple_tools',
        label: t('ONBOARDING_QUESTIONS.CURRENT_SETUP.OPTIONS.multiple_tools'),
      },
      {
        value: 'internal_solution',
        label: t(
          'ONBOARDING_QUESTIONS.CURRENT_SETUP.OPTIONS.internal_solution'
        ),
      },
      {
        value: 'first_setup',
        label: t('ONBOARDING_QUESTIONS.CURRENT_SETUP.OPTIONS.first_setup'),
      },
      {
        value: 'other',
        label: t('ONBOARDING_QUESTIONS.CURRENT_SETUP.OPTIONS.other'),
      },
    ],
  },
  {
    key: 'onboarding_goal',
    title: replaceInstallationName(t('ONBOARDING_QUESTIONS.GOAL.TITLE')),
    icon: 'i-lucide-goal',
    options: [
      {
        value: 'consolidate',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.consolidate'),
      },
      {
        value: 'respond_faster',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.respond_faster'),
      },
      {
        value: 'no_missed_messages',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.no_missed_messages'),
      },
      {
        value: 'automate_with_ai',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.automate_with_ai'),
      },
      {
        value: 'scale_team',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.scale_team'),
      },
      {
        value: 'reduce_costs',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.reduce_costs'),
      },
      {
        value: 'other',
        label: t('ONBOARDING_QUESTIONS.GOAL.OPTIONS.other'),
      },
    ],
  },
]);

const completeOnboarding = async (skip = false) => {
  if (isSubmitting.value) return;

  isSubmitting.value = true;
  try {
    await finishOnboarding({
      onboarding_step: 'questions',
      ...(skip ? {} : answers),
    });
    await store.dispatch('setUser');
    router.push({ name: 'home', params: { accountId: accountId.value } });
  } catch {
    useAlert(t('ONBOARDING_QUESTIONS.ERROR'));
  } finally {
    isSubmitting.value = false;
  }
};
</script>

<template>
  <form @submit.prevent="completeOnboarding()">
    <OnboardingLayout
      :greeting="t('ONBOARDING_QUESTIONS.GREETING')"
      :subtitle="t('ONBOARDING_QUESTIONS.SUBTITLE')"
      :continue-label="t('ONBOARDING_QUESTIONS.CONTINUE')"
      :skip-label="t('ONBOARDING_QUESTIONS.SKIP')"
      :is-loading="isSubmitting"
      @skip="completeOnboarding(true)"
    >
      <OnboardingSection
        v-for="question in questions"
        :key="question.key"
        :title="question.title"
        :icon="question.icon"
      >
        <fieldset
          :disabled="isSubmitting"
          class="min-w-0 divide-y divide-n-weak"
        >
          <legend class="sr-only">{{ question.title }}</legend>
          <label
            v-for="option in question.options"
            :key="option.value"
            class="flex items-center gap-3 p-3 m-0 text-body-main text-n-slate-12 cursor-pointer hover:bg-n-alpha-1"
          >
            <input
              v-model="answers[question.key]"
              type="radio"
              :name="question.key"
              :value="option.value"
              class="!m-0 shrink-0"
            />
            {{ option.label }}
          </label>
        </fieldset>
      </OnboardingSection>
    </OnboardingLayout>
  </form>
</template>
