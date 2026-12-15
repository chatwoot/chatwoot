<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import FilterSelect from 'dashboard/components-next/filter/inputs/FilterSelect.vue';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';
import OnboardingFormRow from './OnboardingFormRow.vue';
import {
  REFERRAL_SOURCE_OPTIONS,
  REFERRAL_SOURCE_DETAILS_MAX_LENGTH,
} from '../shared/constants';

defineProps({ disabled: { type: Boolean, default: false } });
const source = defineModel({ type: String, default: '' });
const details = defineModel('details', { type: String, default: '' });
const { t } = useI18n();

// The account-details card clips overflow; render the menu outside the card.
provideDropdownTeleport();

const options = computed(() =>
  REFERRAL_SOURCE_OPTIONS.map(option => ({
    ...option,
    label:
      option.value === 'ai_assistant'
        ? t('ONBOARDING_NEXT.REFERRAL_SOURCE.AI_ASSISTANT_DESCRIPTION')
        : option.label,
  }))
);
const selectedLabel = computed(() => {
  if (source.value === 'ai_assistant') {
    return t('ONBOARDING_NEXT.REFERRAL_SOURCE.AI_ASSISTANT');
  }
  return (
    options.value.find(option => option.value === source.value)?.label ||
    t('ONBOARDING_NEXT.PLACEHOLDERS.SELECT_REFERRAL_SOURCE')
  );
});
</script>

<template>
  <div>
    <OnboardingFormRow
      :title="t('ONBOARDING_NEXT.FIELDS.REFERRAL_SOURCE')"
      icon="i-lucide-megaphone"
    >
      <FilterSelect v-model="source" :options="options" class="min-w-0">
        <template #trigger="{ toggle, isOpen }">
          <Button
            type="button"
            slate
            ghost
            sm
            trailing-icon
            class="w-full min-w-0 !justify-between !font-normal"
            :label="selectedLabel"
            :icon="isOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
            :aria-label="t('ONBOARDING_NEXT.FIELDS.REFERRAL_SOURCE')"
            :aria-expanded="isOpen"
            :disabled="disabled"
            @click="toggle"
          />
        </template>
      </FilterSelect>
    </OnboardingFormRow>
    <div v-if="source === 'other'" class="px-3 pb-3">
      <Input
        v-model="details"
        size="sm"
        :label="t('ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_LABEL')"
        :placeholder="t('ONBOARDING_NEXT.REFERRAL_SOURCE.OTHER_PLACEHOLDER')"
        :maxlength="REFERRAL_SOURCE_DETAILS_MAX_LENGTH"
        :disabled="disabled"
      />
    </div>
  </div>
</template>
