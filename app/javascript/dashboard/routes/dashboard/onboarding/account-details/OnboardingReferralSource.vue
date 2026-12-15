<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Input from 'dashboard/components-next/input/Input.vue';
import OnboardingFormRow from './OnboardingFormRow.vue';
import OnboardingFormSelect from './OnboardingFormSelect.vue';
import {
  REFERRAL_SOURCE_OPTIONS,
  REFERRAL_SOURCE_DETAILS_MAX_LENGTH,
} from '../shared/constants';

defineProps({ disabled: { type: Boolean, default: false } });
const source = defineModel({ type: String, default: '' });
const details = defineModel('details', { type: String, default: '' });
const { t } = useI18n();

const options = computed(() =>
  REFERRAL_SOURCE_OPTIONS.map(option => ({
    ...option,
    label:
      option.value === 'ai_assistant'
        ? t('ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_AI_ASSISTANT')
        : option.label,
  }))
);
</script>

<template>
  <div>
    <OnboardingFormRow
      :title="t('ONBOARDING_NEXT.FIELDS.REFERRAL_SOURCE')"
      icon="i-lucide-megaphone"
    >
      <OnboardingFormSelect
        v-model="source"
        :options="options"
        :placeholder="t('ONBOARDING_NEXT.PLACEHOLDERS.SELECT_REFERRAL_SOURCE')"
        :aria-label="t('ONBOARDING_NEXT.FIELDS.REFERRAL_SOURCE')"
        :disabled="disabled"
      />
    </OnboardingFormRow>
    <div v-if="source === 'other'" class="ps-9 pe-3 pb-3">
      <Input
        v-model="details"
        class="[&>label]:text-xs [&>label]:font-normal [&>label]:text-n-slate-11"
        :label="t('ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_LABEL')"
        :placeholder="t('ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_PLACEHOLDER')"
        :maxlength="REFERRAL_SOURCE_DETAILS_MAX_LENGTH"
        :disabled="disabled"
      />
    </div>
  </div>
</template>
