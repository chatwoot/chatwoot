import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { fromStripeAmount } from 'dashboard/helper/stripeHelper';

const VISIBLE_CURRENCIES = 3;

export const useRefundSummary = limits => {
  const { t } = useI18n();
  const days = count =>
    t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.DAYS', { count }, count);

  const amounts = computed(() => {
    const values = Object.entries(limits.value.max_amounts).map(
      ([currency, amount]) =>
        `${fromStripeAmount(amount, currency)} ${currency.toUpperCase()}`
    );
    const shown = values.slice(0, VISIBLE_CURRENCIES).join(', ');
    const hidden = values.length - VISIBLE_CURRENCIES;
    if (hidden <= 0) return shown;

    return t(
      'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.MORE_CURRENCIES',
      { amounts: shown, count: hidden },
      hidden
    );
  });

  const countLimit = computed(() => {
    const count = limits.value.max_refunds;
    return t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.COUNT', {
      refunds: t(
        'STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.REFUNDS',
        { count },
        count
      ),
      period: days(limits.value.refund_period_days),
    });
  });

  const preview = computed(() =>
    t('STRIPE_INTEGRATION.CAPTAIN.REFUNDS.SUMMARY.PREVIEW', {
      amounts: amounts.value,
      age: days(limits.value.max_payment_age_days),
      limit: countLimit.value,
    })
  );

  return { amounts, countLimit, preview };
};
