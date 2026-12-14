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
            class="flex gap-4 justify-between items-center px-3.5 py-2.5"
          >
            <div class="flex flex-col gap-0.5 min-w-0">
              <span class="text-body-main text-n-slate-12">
                {{ tool.title }}
              </span>
              <span class="text-xs text-n-slate-11">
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

        <template v-if="isRefundsOn">
          <dl
            class="grid grid-cols-1 sm:grid-cols-[10rem_1fr] gap-x-6 gap-y-2 p-3 m-0 rounded-lg bg-n-alpha-1 text-body-main"
          >
            <dt class="text-n-slate-11">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.TITLE') }}
            </dt>
            <dd class="m-0 text-n-slate-12">{{ largestRefundSummary }}</dd>
            <dt class="text-n-slate-11">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.TITLE') }}
            </dt>
            <dd class="m-0 text-n-slate-12">
              {{
                t(
                  'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.PAYMENT_AGE',
                  { count: refundLimits.max_payment_age_days },
                  refundLimits.max_payment_age_days
                )
              }}
            </dd>
            <dt class="text-n-slate-11">
              {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.PER_CUSTOMER') }}
            </dt>
            <dd class="m-0 text-n-slate-12">
              {{
                t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.COUNT', {
                  refunds: refundLimits.max_refunds,
                  days: refundLimits.refund_period_days,
                })
              }}
            </dd>
          </dl>
          <Button
            sm
            outline
            slate
            class="self-start"
            :label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.EDIT_LIMITS')"
            @click="limitsDialogRef.open(refundLimits)"
          />
        </template>
      </div>
    </template>

    <StripeRefundLimitsDialog
      ref="limitsDialogRef"
      :is-saving="isSaving"
      @save="saveLimits"
    />
  </div>
</template>
