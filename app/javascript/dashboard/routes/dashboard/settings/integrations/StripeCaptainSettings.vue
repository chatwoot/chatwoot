<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';
import Button from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import StripeAssistantAccess from './StripeAssistantAccess.vue';
import StripeRefundLimitsDialog from './StripeRefundLimitsDialog.vue';

import { useRefundSummary } from './useRefundSummary';

const emit = defineEmits(['conflict']);
const { t } = useI18n();

const billingTools = computed(() => [
  {
    id: 'stripe_find_customer',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.FIND_CUSTOMER.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.FIND_CUSTOMER.NOTE'),
    icon: 'i-lucide-user-round-search',
  },
  {
    id: 'stripe_payment_list',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.PAYMENT_LIST.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.PAYMENT_LIST.NOTE'),
    icon: 'i-lucide-credit-card',
  },
  {
    id: 'stripe_invoice_list',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.INVOICE_LIST.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.INVOICE_LIST.NOTE'),
    icon: 'i-lucide-receipt-text',
  },
  {
    id: 'stripe_subscription_list',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.SUBSCRIPTION_LIST.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.SUBSCRIPTION_LIST.NOTE'),
    icon: 'i-lucide-repeat',
  },
]);

const limitsDialogRef = ref(null);
const isLoaded = ref(false);
const isSaving = ref(false);
const isBillingOn = ref(false);
const isRefundsOn = ref(false);
const disabledTools = ref([]);
const refundLimits = ref(null);
const assistants = ref([]);
const lastLimits = ref(null);
const policyRevision = ref(null);
const expectedConnection = ref({});
const limitsDialogAction = ref('enable');
const limitsDialogRevision = ref(null);
const savedSettings = ref({
  enabled: false,
  disabled_tools: [],
  refund_limits: null,
  assistants: [],
  policy_revision: null,
});

const { amounts, countLimit } = useRefundSummary(refundLimits);
const enabledCount = computed(
  () =>
    billingTools.value.filter(tool => !disabledTools.value.includes(tool.id))
      .length
);

const limitSummary = computed(() => [
  {
    label: t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.TITLE'),
    value: amounts.value,
  },
  {
    label: t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.TITLE'),
    value: t(
      'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.PAYMENT_AGE',
      { count: refundLimits.value.max_payment_age_days },
      refundLimits.value.max_payment_age_days
    ),
  },
  {
    label: t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.PER_CUSTOMER'),
    value: countLimit.value,
  },
]);

const applySettings = settings => {
  const {
    enabled,
    disabled_tools: disabled = [],
    refund_limits: limits,
    assistants: assistantList = [],
    policy_revision: revision = null,
    hook_id: hookId,
    stripe_account_id: stripeAccountId,
    mode,
  } = settings;
  savedSettings.value = settings;
  isBillingOn.value = enabled;
  disabledTools.value = [...disabled];
  isRefundsOn.value = enabled && !!limits;
  refundLimits.value = limits;
  assistants.value = assistantList;
  policyRevision.value = revision;
  expectedConnection.value = {
    ...(hookId !== undefined && { expected_hook_id: hookId }),
    ...(stripeAccountId !== undefined && {
      expected_stripe_account_id: stripeAccountId,
    }),
    ...(mode !== undefined && { expected_mode: mode }),
  };
  if (limits) lastLimits.value = limits;
};

const handleConflict = async conflictSettings => {
  if (conflictSettings) {
    applySettings(conflictSettings);
  } else {
    try {
      const { data } = await CaptainStripeSettingsAPI.get();
      applySettings(data);
    } catch {
      applySettings(savedSettings.value);
    }
  }
  limitsDialogRef.value?.close?.();
  emit('conflict');
  useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.CONFLICT'));
};

const save = async payload => {
  isSaving.value = true;
  try {
    const { data } = await CaptainStripeSettingsAPI.update({
      ...expectedConnection.value,
      ...payload,
    });
    applySettings(data);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.SUCCESS'));
    return true;
  } catch (err) {
    if (err?.response?.status === 409) {
      await handleConflict(err.response.data?.settings);
      return false;
    }
    applySettings(savedSettings.value);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const toggleBilling = () => save({ enabled: isBillingOn.value });

const toggleTool = (toolId, isEnabled) => {
  const nextDisabled = isEnabled
    ? disabledTools.value.filter(id => id !== toolId)
    : [...new Set([...disabledTools.value, toolId])];
  disabledTools.value = nextDisabled;
  save({ tool: { id: toolId, enabled: isEnabled } });
};

const openEditLimits = () => {
  limitsDialogAction.value = 'edit';
  limitsDialogRevision.value = policyRevision.value;
  limitsDialogRef.value.open(refundLimits.value);
};

const toggleRefunds = () => {
  if (!isRefundsOn.value) {
    save({ refund_limits: null });
    return;
  }

  isRefundsOn.value = false;
  limitsDialogAction.value = 'enable';
  limitsDialogRevision.value = policyRevision.value;
  limitsDialogRef.value.open(lastLimits.value, true);
};

const saveLimits = async limits => {
  const payload = {
    refund_limits: limits,
    refund_limits_action: limitsDialogAction.value,
  };
  if (limitsDialogAction.value === 'edit' && limitsDialogRevision.value) {
    payload.expected_revision = limitsDialogRevision.value;
  }
  const isSaved = await save(payload);
  if (isSaved) limitsDialogRef.value.close();
};

onMounted(async () => {
  try {
    const { data } = await CaptainStripeSettingsAPI.get();
    applySettings(data);
    isLoaded.value = true;
  } catch {
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.LOAD_ERROR'));
  }
});
</script>

<template>
  <div class="flex flex-col gap-6 w-full">
    <SettingsToggleSection
      :header="t('STRIPE_INTEGRATION.CAPTAIN.TITLE')"
      :description="t('STRIPE_INTEGRATION.CAPTAIN.NOTE')"
      hide-toggle
      compact
    >
      <template v-if="isLoaded" #editor>
        <div class="flex flex-col divide-y divide-n-weak">
          <section class="flex flex-col gap-1 py-3">
            <div class="flex gap-3 justify-between items-center px-4">
              <span class="text-heading-3 text-n-slate-12">
                {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.TITLE') }}
              </span>
              <Switch
                v-model="isBillingOn"
                :aria-label="t('STRIPE_INTEGRATION.CAPTAIN.BILLING.TITLE')"
                :disabled="isSaving"
                @update:model-value="toggleBilling"
              />
            </div>
            <p class="px-4 mb-0 text-body-main text-n-slate-11">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.NOTE') }}
            </p>
            <details v-if="isBillingOn" class="group">
              <summary
                class="flex items-center gap-2 px-4 pt-2 cursor-pointer list-none group-open:pb-2 text-body-main text-n-slate-12"
              >
                <Icon
                  icon="i-lucide-chevron-down"
                  class="size-4 text-n-slate-11 group-open:rotate-180"
                />
                {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.ADVANCED') }}
                <span class="ms-auto text-body-main text-n-slate-11">
                  {{
                    t('STRIPE_INTEGRATION.CAPTAIN.BILLING.ACCESS', {
                      enabled: enabledCount,
                      total: billingTools.length,
                    })
                  }}
                </span>
              </summary>
              <ul class="flex flex-col m-0 list-none">
                <li
                  v-for="tool in billingTools"
                  :key="tool.id"
                  class="flex gap-3 items-center py-1.5 px-4"
                >
                  <div
                    class="flex justify-center items-center rounded-lg size-8 shrink-0 outline outline-1 -outline-offset-1 outline-n-weak"
                  >
                    <Icon :icon="tool.icon" class="size-4 text-n-slate-11" />
                  </div>
                  <div class="flex flex-col flex-1 min-w-0">
                    <span class="text-heading-3 text-n-slate-12">
                      {{ tool.title }}
                    </span>
                    <span class="text-body-main text-n-slate-11">
                      {{ tool.note }}
                    </span>
                  </div>
                  <Switch
                    :aria-label="tool.title"
                    :model-value="!disabledTools.includes(tool.id)"
                    :disabled="isSaving"
                    @update:model-value="toggleTool(tool.id, $event)"
                  />
                </li>
              </ul>
            </details>
          </section>

          <section class="flex flex-col gap-1 py-3">
            <div class="flex gap-3 justify-between items-center px-4">
              <span class="text-heading-3 text-n-slate-12">
                {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.TITLE') }}
              </span>
              <Switch
                v-model="isRefundsOn"
                :aria-label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.TITLE')"
                :disabled="!isBillingOn || isSaving"
                @update:model-value="toggleRefunds"
              />
            </div>
            <p
              class="px-4 mb-0 text-body-main"
              :class="isBillingOn ? 'text-n-slate-11' : 'text-n-amber-11'"
            >
              {{
                isBillingOn
                  ? t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.NOTE')
                  : t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.LOCKED')
              }}
            </p>
            <div v-if="isRefundsOn" class="flex flex-col gap-2 px-4 pt-3">
              <div class="flex flex-wrap gap-x-4 gap-y-3 items-center">
                <dl
                  class="grid flex-1 grid-cols-1 gap-4 m-0 min-w-0 sm:grid-cols-3"
                >
                  <div
                    v-for="limit in limitSummary"
                    :key="limit.label"
                    class="flex flex-col gap-0.5 min-w-0"
                  >
                    <dt class="text-body-main text-n-slate-11">
                      {{ limit.label }}
                    </dt>
                    <dd class="m-0 text-heading-3 text-n-slate-12">
                      {{ limit.value }}
                    </dd>
                  </div>
                </dl>
                <Button
                  sm
                  faded
                  slate
                  icon="i-lucide-pencil"
                  :label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.EDIT_LIMITS')"
                  @click="openEditLimits"
                />
              </div>
              <p class="mb-0 text-body-main text-n-slate-11">
                {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DISABLE_NOTE') }}
              </p>
            </div>
          </section>
        </div>
      </template>
    </SettingsToggleSection>

    <StripeRefundLimitsDialog
      ref="limitsDialogRef"
      :is-saving="isSaving"
      @save="saveLimits"
    />

    <StripeAssistantAccess
      v-if="isLoaded && isBillingOn && assistants.length"
      :assistants="assistants"
      :default-refund-limits="refundLimits"
      :expected-connection="expectedConnection"
      @saved="applySettings"
      @conflict="handleConflict"
    />
  </div>
</template>
