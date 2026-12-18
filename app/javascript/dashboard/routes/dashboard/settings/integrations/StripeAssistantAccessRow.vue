<script setup>
import { computed, toRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import FilterSelect from 'dashboard/components-next/filter/inputs/FilterSelect.vue';

import { useRefundSummary } from './useRefundSummary';

const props = defineProps({
  assistant: { type: Object, required: true },
  avatarUrl: { type: String, default: '' },
  hasDefaultRefunds: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['change', 'editLimits']);

const ACCESS = {
  DEFAULT: 'default',
  CUSTOM: 'custom',
  BILLING_ONLY: 'billing_only',
  NONE: 'none',
};

const { t } = useI18n();
const { amounts, countLimit } = useRefundSummary(
  toRef(() => props.assistant.refund_limits)
);

const options = computed(() => [
  {
    value: ACCESS.DEFAULT,
    label: t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.OPTIONS.DEFAULT'),
  },
  {
    value: ACCESS.CUSTOM,
    label: t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.OPTIONS.CUSTOM'),
  },
  {
    value: ACCESS.BILLING_ONLY,
    label: t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.OPTIONS.BILLING_ONLY'),
  },
  {
    value: ACCESS.NONE,
    label: t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.OPTIONS.NONE'),
  },
]);

const isCustom = computed(() => props.assistant.access === ACCESS.CUSTOM);
const isDefault = computed(() => props.assistant.access === ACCESS.DEFAULT);

const accessLabel = computed(
  () =>
    options.value.find(({ value }) => value === props.assistant.access)?.label
);

const select = access => {
  if (access === ACCESS.CUSTOM) emit('editLimits');
  else emit('change', access);
};

const inboxNames = computed(() =>
  props.assistant.inboxes.length
    ? props.assistant.inboxes.map(inbox => inbox.name).join(', ')
    : t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NO_INBOXES')
);

const summary = computed(() => {
  switch (props.assistant.access) {
    case ACCESS.CUSTOM:
      return t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.SUMMARY.CUSTOM', {
        amounts: amounts.value,
        limit: countLimit.value,
      });
    case ACCESS.BILLING_ONLY:
      return t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.SUMMARY.BILLING_ONLY');
    case ACCESS.NONE:
      return t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.SUMMARY.NONE');
    default:
      return props.hasDefaultRefunds
        ? t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.SUMMARY.DEFAULT_REFUNDS')
        : t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.SUMMARY.DEFAULT_BILLING');
  }
});
</script>

<template>
  <div
    class="flex flex-col gap-2 px-4 py-2.5 sm:flex-row sm:gap-3 sm:items-start"
  >
    <div class="flex flex-1 gap-3 items-start min-w-0">
      <Avatar
        :src="avatarUrl"
        :name="assistant.name"
        :size="32"
        class="mt-1.5"
      />
      <div class="flex flex-col flex-1 min-w-0">
        <div class="flex gap-2 min-w-0">
          <span
            class="max-w-full truncate shrink-0 text-heading-3 text-n-slate-12"
          >
            {{ assistant.name }}
          </span>
          <span
            class="min-w-0 truncate text-body-main text-n-slate-11"
            :title="inboxNames"
          >
            {{ inboxNames }}
          </span>
        </div>
        <span class="text-body-main text-n-slate-11">{{ summary }}</span>
      </div>
    </div>
    <div
      role="group"
      class="flex gap-2 items-center shrink-0 ps-11 sm:ps-0 sm:mt-1.5"
      :aria-label="
        t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.ACCESS_LABEL', {
          name: assistant.name,
        })
      "
    >
      <Button
        v-if="isCustom"
        sm
        faded
        slate
        icon="i-lucide-pencil"
        :disabled="disabled"
        :label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.EDIT_LIMITS')"
        @click="emit('editLimits')"
      />
      <FilterSelect
        :model-value="assistant.access"
        :options="options"
        @update:model-value="select"
      >
        <template #trigger="{ toggle, isOpen }">
          <Button
            sm
            slate
            trailing-icon
            icon="i-lucide-chevron-down"
            :variant="isDefault ? 'ghost' : 'faded'"
            :class="{ '!text-n-slate-11': isDefault }"
            :label="accessLabel"
            :disabled="disabled"
            :aria-expanded="isOpen"
            @click="toggle"
          />
        </template>
      </FilterSelect>
    </div>
  </div>
</template>
