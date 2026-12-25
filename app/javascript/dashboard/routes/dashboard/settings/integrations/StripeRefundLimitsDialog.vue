<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  fromStripeAmount,
  stripeCurrencyDigits,
  toStripeAmount,
} from 'dashboard/helper/stripeHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';

import { useRefundSummary } from './useRefundSummary';

const props = defineProps({
  isSaving: { type: Boolean, default: false },
  title: { type: String, default: '' },
});

const emit = defineEmits(['save', 'close']);

const currencies = Intl.supportedValuesOf('currency').map(code => ({
  value: code,
  label: code,
}));
const MAX_CURRENCIES = 30;
const MAX_AMOUNT = 99999999;
const MAX_DAYS = 365;
const MAX_REFUNDS = 100;
const DEFAULT_CURRENCY = { currency: '', amount: '' };

const { t } = useI18n();

const dialogRef = ref(null);
const enabling = ref(false);
const maxAmounts = ref([{ ...DEFAULT_CURRENCY }]);
const maxPaymentAgeDays = ref('');
const maxRefunds = ref('');
const refundPeriodDays = ref('');

const currencyOptions = current =>
  currencies.filter(
    ({ value }) =>
      value === current || !maxAmounts.value.some(row => row.currency === value)
  );

const isWholeNumber = (value, max) =>
  Number.isInteger(value) && value >= 1 && value <= max;

const isAmountValid = ({ currency, amount }) => {
  if (!currency || amount === '') return false;

  const smallestUnit = toStripeAmount(amount, currency);
  return (
    fromStripeAmount(smallestUnit, currency) === amount &&
    smallestUnit >= 1 &&
    smallestUnit <= MAX_AMOUNT
  );
};

const hasUniqueCurrencies = computed(() => {
  const codes = maxAmounts.value.map(row => row.currency.toLowerCase());
  return new Set(codes).size === codes.length;
});

const areLimitsValid = computed(
  () =>
    maxAmounts.value.length <= MAX_CURRENCIES &&
    maxAmounts.value.every(isAmountValid) &&
    hasUniqueCurrencies.value &&
    isWholeNumber(maxPaymentAgeDays.value, MAX_DAYS) &&
    isWholeNumber(maxRefunds.value, MAX_REFUNDS) &&
    isWholeNumber(refundPeriodDays.value, MAX_DAYS)
);

const validationMessage = computed(() => {
  const invalid = maxAmounts.value.find(
    row => row.currency && row.amount !== '' && !isAmountValid(row)
  );
  if (invalid) {
    const { currency } = invalid;
    return t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.INVALID_AMOUNT', {
      currency,
      digits: stripeCurrencyDigits(currency),
      maximum: fromStripeAmount(MAX_AMOUNT, currency),
    });
  }
  if (
    [maxPaymentAgeDays.value, refundPeriodDays.value].some(
      value => value !== '' && !isWholeNumber(value, MAX_DAYS)
    )
  ) {
    return t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.INVALID_DAYS');
  }
  if (
    maxRefunds.value !== '' &&
    !isWholeNumber(maxRefunds.value, MAX_REFUNDS)
  ) {
    return t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.INVALID_COUNT');
  }
  return '';
});

const addCurrency = () => maxAmounts.value.push({ ...DEFAULT_CURRENCY });
const removeCurrency = index => maxAmounts.value.splice(index, 1);

const open = (limits, enableRefunds = false) => {
  enabling.value = enableRefunds;
  if (limits) {
    maxAmounts.value = Object.entries(limits.max_amounts).map(
      ([currency, amount]) => ({
        currency: currency.toUpperCase(),
        amount: fromStripeAmount(amount, currency),
      })
    );
    maxPaymentAgeDays.value = limits.max_payment_age_days;
    maxRefunds.value = limits.max_refunds;
    refundPeriodDays.value = limits.refund_period_days;
  } else {
    maxAmounts.value = [{ ...DEFAULT_CURRENCY }];
    maxPaymentAgeDays.value = '';
    maxRefunds.value = '';
    refundPeriodDays.value = '';
  }
  dialogRef.value.open();
};

const close = () => dialogRef.value.close();

const draft = computed(() => ({
  max_amounts: Object.fromEntries(
    maxAmounts.value.map(({ currency, amount }) => [
      currency.toLowerCase(),
      toStripeAmount(amount, currency),
    ])
  ),
  max_payment_age_days: maxPaymentAgeDays.value,
  max_refunds: maxRefunds.value,
  refund_period_days: refundPeriodDays.value,
}));
const { preview } = useRefundSummary(draft);

const save = () => {
  if (areLimitsValid.value && !props.isSaving) emit('save', draft.value);
};

defineExpose({ open, close });
</script>

<template>
  <Dialog
    ref="dialogRef"
    overflow-y-auto
    width="lg"
    :title="title || t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.TITLE')"
    :description="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.NOTE')"
    :confirm-button-label="
      enabling
        ? t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.ENABLE')
        : t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.SAVE')
    "
    :disable-confirm-button="!areLimitsValid"
    :is-loading="isSaving"
    @confirm="save"
    @close="emit('close')"
  >
    <div class="flex flex-col gap-4">
      <div class="flex flex-col gap-2">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.TITLE') }}
        </span>
        <div
          v-for="(row, index) in maxAmounts"
          :key="index"
          class="flex gap-2 items-center"
        >
          <div class="w-32 shrink-0">
            <ComboBox
              v-model="row.currency"
              :options="currencyOptions(row.currency)"
              :display-label="row.currency"
              class="[&>div>button]:bg-n-alpha-black2 [&>div>button]:outline-offset-[-1px]"
              :placeholder="
                t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.CURRENCY')
              "
            />
          </div>
          <Input
            v-model="row.amount"
            type="number"
            class="min-w-0 flex-1"
            step="any"
            min="0"
            :aria-label="
              t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.AMOUNT')
            "
            :placeholder="
              t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.AMOUNT')
            "
          />
          <Button
            v-if="maxAmounts.length > 1"
            type="button"
            icon="i-lucide-trash-2"
            ghost
            slate
            class="flex-shrink-0"
            :aria-label="
              t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.REMOVE')
            "
            @click="removeCurrency(index)"
          />
        </div>
        <Button
          v-if="maxAmounts.length < MAX_CURRENCIES"
          type="button"
          icon="i-lucide-plus"
          sm
          link
          slate
          class="self-start"
          :label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.ADD')"
          @click="addCurrency"
        />
      </div>

      <div class="flex flex-col gap-2">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.TITLE') }}
        </span>
        <div class="flex items-center gap-2 text-body-main text-n-slate-11">
          <Input
            v-model="maxPaymentAgeDays"
            class="min-w-0 w-20"
            type="number"
            min="1"
            :max="String(MAX_DAYS)"
            :aria-label="
              t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.TITLE')
            "
          />
          {{
            t(
              'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.AFTER',
              maxPaymentAgeDays === 1 ? 1 : 2
            )
          }}
        </div>
      </div>

      <div class="flex flex-col gap-2">
        <span class="text-heading-3 text-n-slate-12">{{
          t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.HEADING')
        }}</span>
        <div class="flex items-center gap-2 text-body-main text-n-slate-11">
          <Input
            v-model="maxRefunds"
            class="min-w-0 w-20"
            type="number"
            min="1"
            :max="String(MAX_REFUNDS)"
            :aria-label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.TITLE')"
          />
          {{
            t(
              'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.WITHIN',
              maxRefunds === 1 ? 1 : 2
            )
          }}
          <Input
            v-model="refundPeriodDays"
            class="min-w-0 w-20"
            type="number"
            min="1"
            :max="String(MAX_DAYS)"
            :aria-label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.PERIOD')"
          />
          {{
            t(
              'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.DAYS',
              refundPeriodDays === 1 ? 1 : 2
            )
          }}
        </div>
      </div>

      <p
        v-if="areLimitsValid"
        aria-live="polite"
        class="mb-0 text-body-main text-n-slate-11"
      >
        {{ preview }}
      </p>
      <p
        v-else-if="validationMessage"
        role="alert"
        class="mb-0 text-body-main text-n-amber-11"
      >
        {{ validationMessage }}
      </p>
    </div>
  </Dialog>
</template>
