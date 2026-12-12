<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  fromStripeAmount,
  toStripeAmount,
} from 'dashboard/helper/stripeHelper';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const CURRENCY_CODE = /^[A-Za-z]{3}$/;
const MAX_CURRENCIES = 30;
const MAX_AMOUNT = 99999999;
const MAX_DAYS = 365;
const MAX_REFUNDS = 100;
const DEFAULT_CURRENCY = { currency: '', amount: '' };

const { t } = useI18n();

const isLoaded = ref(false);
const isSaving = ref(false);
const isBillingOn = ref(false);
const isRefundsOn = ref(false);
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

const canSave = computed(
  () => !isSaving.value && (!isRefundsOn.value || areLimitsValid.value)
);

const refundLimits = computed(() => ({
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

const applySettings = ({ enabled, refund_limits: limits }) => {
  isBillingOn.value = enabled;
  isRefundsOn.value = enabled && !!limits;
  if (!limits) return;

  maxAmounts.value = Object.entries(limits.max_amounts).map(
    ([currency, amount]) => ({
      currency: currency.toUpperCase(),
      amount: fromStripeAmount(amount, currency),
    })
  );
  maxPaymentAgeDays.value = limits.max_payment_age_days;
  maxRefunds.value = limits.max_refunds;
  refundPeriodDays.value = limits.refund_period_days;
};

const toggleBilling = () => {
  if (!isBillingOn.value) isRefundsOn.value = false;
};

const addCurrency = () => maxAmounts.value.push({ ...DEFAULT_CURRENCY });
const removeCurrency = index => maxAmounts.value.splice(index, 1);

const save = async () => {
  isSaving.value = true;
  try {
    const { data } = await CaptainStripeSettingsAPI.update({
      enabled: isBillingOn.value,
      refund_limits: isRefundsOn.value ? refundLimits.value : null,
    });
    applySettings(data);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.SUCCESS'));
  } catch {
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.ERROR'));
  } finally {
    isSaving.value = false;
  }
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

    <div v-if="isLoaded" class="flex flex-col gap-3 px-5 py-4">
      <div
        class="flex gap-4 justify-between items-center p-3 w-full rounded-xl border border-n-weak bg-n-solid-1"
      >
        <div class="flex flex-col gap-0.5 min-w-0">
          <span class="text-body-main text-n-slate-12">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.TITLE') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.BILLING.NOTE') }}
          </span>
        </div>
        <Switch v-model="isBillingOn" @change="toggleBilling" />
      </div>

      <div
        class="flex flex-col w-full rounded-xl border border-n-weak bg-n-solid-1"
      >
        <div class="flex gap-4 justify-between items-center p-3">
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
          <Switch v-model="isRefundsOn" :disabled="!isBillingOn" />
        </div>

        <div
          v-if="isRefundsOn"
          class="flex flex-col gap-6 p-3 border-t border-n-weak"
        >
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
                :aria-label="
                  t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.TITLE')
                "
              />
              {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.MIDDLE') }}
              <Input
                v-model="refundPeriodDays"
                type="number"
                size="sm"
                class="w-20"
                min="1"
                :aria-label="
                  t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.SUFFIX')
                "
              />
              {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.COUNT.SUFFIX') }}
            </div>
          </div>

          <p v-if="!areLimitsValid" class="mb-0 text-body-main text-n-amber-11">
            {{ t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.INVALID') }}
          </p>
        </div>
      </div>

      <Button
        sm
        class="self-end"
        :label="t('STRIPE_INTEGRATION.CAPTAIN.SAVE')"
        :disabled="!canSave"
        :is-loading="isSaving"
        @click="save"
      />
    </div>
  </div>
</template>
