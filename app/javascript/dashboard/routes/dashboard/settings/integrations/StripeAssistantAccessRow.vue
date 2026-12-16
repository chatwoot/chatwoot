<script setup>
import { computed, toRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';

import { useRefundSummary } from './useRefundSummary';

const props = defineProps({
  assistant: { type: Object, required: true },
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
    class="flex flex-col gap-3 justify-between px-5 py-4 sm:flex-row sm:items-center"
  >
    <div class="flex flex-col gap-0.5 min-w-0">
      <span class="text-body-main text-n-slate-12">{{ assistant.name }}</span>
      <span class="text-label-small text-n-slate-11">{{ inboxNames }}</span>
      <span class="text-body-main text-n-slate-11">{{ summary }}</span>
    </div>
    <div class="flex flex-shrink-0 gap-2 items-center">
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
      <Select
        :model-value="assistant.access"
        :options="options"
        :disabled="disabled"
        :aria-label="
          t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.ACCESS_LABEL', {
            name: assistant.name,
          })
        "
        @update:model-value="emit('change', $event)"
      />
    </div>
  </div>
</template>
