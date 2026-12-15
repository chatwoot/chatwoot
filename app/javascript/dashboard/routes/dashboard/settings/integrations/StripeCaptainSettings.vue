<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { fromStripeAmount } from 'dashboard/helper/stripeHelper';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';
import Button from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import StripeRefundLimitsDialog from './StripeRefundLimitsDialog.vue';

const VISIBLE_CURRENCIES = 3;

const { t } = useI18n();

const billingTools = computed(() => [
  {
    id: 'stripe_find_customer',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.FIND_CUSTOMER.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.FIND_CUSTOMER.NOTE'),
  },
  {
    id: 'stripe_payment_list',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.PAYMENT_LIST.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.PAYMENT_LIST.NOTE'),
  },
  {
    id: 'stripe_invoice_list',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.INVOICE_LIST.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.INVOICE_LIST.NOTE'),
  },
  {
    id: 'stripe_subscription_list',
    title: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.SUBSCRIPTION_LIST.TITLE'),
    note: t('STRIPE_INTEGRATION.CAPTAIN.TOOLS.SUBSCRIPTION_LIST.NOTE'),
  },
]);

const limitsDialogRef = ref(null);
const isLoaded = ref(false);
const isSaving = ref(false);
const isBillingOn = ref(false);
const isRefundsOn = ref(false);
const disabledTools = ref([]);
const refundLimits = ref(null);
// Limits from the last save, kept so that turning refunds off and on again
// opens the dialog with the earlier values.
const lastLimits = ref(null);
const savedSettings = ref({
  enabled: false,
  disabled_tools: [],
  refund_limits: null,
});

const largestRefunds = computed(() =>
  Object.entries(refundLimits.value.max_amounts).map(
    ([currency, amount]) =>
      `${fromStripeAmount(amount, currency)} ${currency.toUpperCase()}`
  )
);

const largestRefundSummary = computed(() => {
  const shown = largestRefunds.value.slice(0, VISIBLE_CURRENCIES).join(', ');
  const hidden = largestRefunds.value.length - VISIBLE_CURRENCIES;
  if (hidden <= 0) return shown;

  return t(
    'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.MORE_CURRENCIES',
    { amounts: shown, count: hidden },
    hidden
  );
});

const limitSummary = computed(() => [
  {
    label: t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.TITLE'),
    value: largestRefundSummary.value,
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
    value: t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.COUNT', {
      refunds: refundLimits.value.max_refunds,
      days: refundLimits.value.refund_period_days,
    }),
  },
]);

const applySettings = settings => {
  const {
    enabled,
    disabled_tools: disabled = [],
    refund_limits: limits,
  } = settings;
  savedSettings.value = settings;
  isBillingOn.value = enabled;
  disabledTools.value = [...disabled];
  isRefundsOn.value = enabled && !!limits;
  refundLimits.value = limits;
  if (limits) lastLimits.value = limits;
};

const save = async ({ enabled, limits, disabled = disabledTools.value }) => {
  isSaving.value = true;
  try {
    const { data } = await CaptainStripeSettingsAPI.update({
      enabled,
      disabled_tools: disabled,
      refund_limits: enabled ? limits : null,
    });
    applySettings(data);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.SUCCESS'));
    return true;
  } catch {
    applySettings(savedSettings.value);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const toggleBilling = () =>
  save({ enabled: isBillingOn.value, limits: refundLimits.value });

const toggleTool = (toolId, isEnabled) => {
  const nextDisabled = isEnabled
    ? disabledTools.value.filter(id => id !== toolId)
    : [...new Set([...disabledTools.value, toolId])];
  disabledTools.value = nextDisabled;
  save({
    enabled: true,
    limits: refundLimits.value,
    disabled: nextDisabled,
  });
};

const toggleRefunds = () => {
  if (!isRefundsOn.value) {
    save({ enabled: true, limits: null });
    return;
  }

  // The backend keeps refunds off until limits are saved, so the switch goes
  // back to off here and turns on only after the dialog saves.
  isRefundsOn.value = false;
  limitsDialogRef.value.open(lastLimits.value);
};

const saveLimits = async limits => {
  const isSaved = await save({ enabled: true, limits });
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
  <div
    class="flex flex-col w-full outline-1 outline outline-n-container rounded-xl bg-n-solid-2 divide-y divide-n-weak"
  >
    <div class="flex flex-col gap-2 items-start px-5 py-4">
      <h3 class="flex gap-2 items-center text-heading-2 text-n-slate-12">
        <span class="i-woot-captain size-4" />
        {{ t('STRIPE_INTEGRATION.CAPTAIN.TITLE') }}
      </h3>
      <p class="mb-0 text-body-para text-n-slate-11">
        {{ t('STRIPE_INTEGRATION.CAPTAIN.NOTE') }}
      </p>
    </div>

    <template v-if="isLoaded">
      <div class="flex flex-col gap-3 px-5 py-4">
        <div class="flex gap-4 justify-between items-center">
          <div class="flex flex-col gap-0.5 min-w-0">
            <span class="text-body-main text-n-slate-12">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.TITLE') }}
            </span>
            <span class="text-body-main text-n-slate-11">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.NOTE') }}
            </span>
          </div>
          <Switch
            v-model="isBillingOn"
            :disabled="isSaving"
            @change="toggleBilling"
          />
        </div>

        <div
          v-if="isBillingOn"
          class="flex flex-col divide-y divide-n-weak rounded-lg bg-n-alpha-1"
        >
          <div
            v-for="tool in billingTools"
            :key="tool.id"
            class="flex gap-4 justify-between items-center px-4 py-3"
          >
            <div class="flex flex-col gap-0.5 min-w-0">
              <span class="text-body-main text-n-slate-12">
                {{ tool.title }}
              </span>
              <span class="text-label-small text-n-slate-11">
                {{ tool.note }}
              </span>
            </div>
            <Switch
              :model-value="!disabledTools.includes(tool.id)"
              :disabled="isSaving"
              @update:model-value="toggleTool(tool.id, $event)"
            />
          </div>
        </div>
      </div>

      <div class="flex flex-col gap-3 px-5 py-4">
        <div class="flex gap-4 justify-between items-center">
          <div class="flex flex-col gap-0.5 min-w-0">
            <span class="text-body-main text-n-slate-12">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.TITLE') }}
            </span>
            <span
              class="text-body-main"
              :class="isBillingOn ? 'text-n-slate-11' : 'text-n-amber-11'"
            >
              {{
                isBillingOn
                  ? t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.NOTE')
                  : t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.LOCKED')
              }}
            </span>
          </div>
          <Switch
            v-model="isRefundsOn"
            :disabled="!isBillingOn || isSaving"
            @change="toggleRefunds"
          />
        </div>

        <div
          v-if="isRefundsOn"
          class="flex flex-col gap-3 justify-between items-start px-4 py-3 rounded-lg sm:flex-row bg-n-alpha-1"
        >
          <dl class="flex flex-col gap-3 m-0 min-w-0 sm:gap-2 text-body-main">
            <div
              v-for="limit in limitSummary"
              :key="limit.label"
              class="flex flex-col gap-0.5 sm:flex-row sm:gap-6"
            >
              <dt class="flex-shrink-0 sm:w-40 text-n-slate-11">
                {{ limit.label }}
              </dt>
              <dd class="m-0 text-n-slate-12">{{ limit.value }}</dd>
            </div>
          </dl>
          <Button
            sm
            faded
            slate
            icon="i-lucide-pencil"
            class="flex-shrink-0"
            :label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.EDIT_LIMITS')"
            @click="limitsDialogRef.open(refundLimits)"
          />
        </div>
      </div>
    </template>

    <StripeRefundLimitsDialog
      ref="limitsDialogRef"
      :is-saving="isSaving"
      @save="saveLimits"
    />
  </div>
</template>
