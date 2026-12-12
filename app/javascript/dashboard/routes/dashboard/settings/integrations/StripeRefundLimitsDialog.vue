<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  fromStripeAmount,
  toStripeAmount,
} from 'dashboard/helper/stripeHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';

defineProps({
  isSaving: { type: Boolean, default: false },
});

const emit = defineEmits(['save', 'close']);

const CURRENCY_CODE = /^[A-Za-z]{3}$/;
const MAX_CURRENCIES = 30;
const MAX_AMOUNT = 99999999;
const MAX_DAYS = 365;
const MAX_REFUNDS = 100;
const DEFAULT_CURRENCY = { currency: '', amount: '' };

const { t } = useI18n();

const dialogRef = ref(null);
const maxAmounts = ref([{ ...DEFAULT_CURRENCY }]);
const maxPaymentAgeDays = ref('');
const maxRefunds = ref('');
const refundPeriodDays = ref('');

const isWholeNumber = (value, max) =>
  Number.isInteger(value) && value >= 1 && value <= max;

const isAmountValid = ({ currency, amount }) => {
  if (!CURRENCY_CODE.test(currency) || amount === '') return false;

  const smallestUnit = toStripeAmount(amount, currency);
  return (
    Number.isFinite(smallestUnit) &&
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

const addCurrency = () => maxAmounts.value.push({ ...DEFAULT_CURRENCY });
const removeCurrency = index => maxAmounts.value.splice(index, 1);

const open = limits => {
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
  }
  dialogRef.value.open();
};

const close = () => dialogRef.value.close();

const save = () => {
  emit('save', {
    max_amounts: Object.fromEntries(
      maxAmounts.value.map(({ currency, amount }) => [
        currency.toLowerCase(),
        toStripeAmount(amount, currency),
      ])
    ),
    max_payment_age_days: maxPaymentAgeDays.value,
    max_refunds: maxRefunds.value,
    refund_period_days: refundPeriodDays.value,
  });
};

defineExpose({ open, close });
</script>

<template>
  <Dialog
    ref="dialogRef"
    overflow-y-auto
    :title="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.TITLE')"
    :description="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.NOTE')"
    :confirm-button-label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.DIALOG.SAVE')"
    :disable-confirm-button="!areLimitsValid"
    :is-loading="isSaving"
    @confirm="save"
    @close="emit('close')"
  >
    <div class="flex flex-col gap-6">
      <div class="flex flex-col gap-2">
        <div class="flex flex-col gap-0.5">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.TITLE') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.NOTE') }}
          </span>
        </div>
        <div
          v-for="(row, index) in maxAmounts"
          :key="index"
          class="flex gap-2 items-center"
        >
          <Input
            v-model="row.currency"
            size="sm"
            class="w-24"
            custom-input-class="uppercase"
            maxlength="3"
            :aria-label="
              t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.CURRENCY')
            "
            :placeholder="
              t(
                'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.MAX_AMOUNT.CURRENCY_PLACEHOLDER'
              )
            "
          />
          <Input
            v-model="row.amount"
            type="number"
            size="sm"
            class="w-40"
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
            sm
            ghost
            slate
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
        <div class="flex flex-col gap-0.5">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.TITLE') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.NOTE') }}
          </span>
        </div>
        <div class="flex gap-2 items-center text-body-main text-n-slate-11">
          <Input
            v-model="maxPaymentAgeDays"
            type="number"
            size="sm"
            class="w-24"
            min="1"
            :aria-label="
              t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.TITLE')
            "
          />
          {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.PAYMENT_AGE.SUFFIX') }}
        </div>
      </div>

      <div class="flex flex-col gap-2">
        <div class="flex flex-col gap-0.5">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.TITLE') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.NOTE') }}
          </span>
        </div>
        <div
          class="flex flex-wrap gap-2 items-center text-body-main text-n-slate-11"
        >
          {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.PREFIX') }}
          <Input
            v-model="maxRefunds"
            type="number"
            size="sm"
            class="w-20"
            min="1"
            :aria-label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.TITLE')"
          />
          {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.MIDDLE') }}
          <Input
            v-model="refundPeriodDays"
            type="number"
            size="sm"
            class="w-20"
            min="1"
            :aria-label="t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.SUFFIX')"
          />
          {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.SUFFIX') }}
        </div>
      </div>

      <p v-if="!areLimitsValid" class="mb-0 text-body-main text-n-amber-11">
        {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.INVALID') }}
      </p>
    </div>
  </Dialog>
</template>
