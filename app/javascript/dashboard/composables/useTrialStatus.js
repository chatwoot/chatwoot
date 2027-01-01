import { computed } from 'vue';
import { differenceInCalendarDays } from 'date-fns';
import { useNow } from '@vueuse/core';
import { useAccount } from './useAccount';
import {
  TRIAL_ENDING_SOON_DAYS,
  TRIAL_CLOCK_INTERVAL_MS,
} from 'dashboard/constants/billing';

export function useTrialStatus() {
  const { currentAccount } = useAccount();
  const now = useNow({ interval: TRIAL_CLOCK_INTERVAL_MS });

  const customAttributes = computed(
    () => currentAccount.value?.custom_attributes || {}
  );

  const trialEndsAt = computed(() => {
    const { subscription_status: status, trial_ends_at: endsAt } =
      customAttributes.value;
    return status === 'trialing' && endsAt ? new Date(endsAt) : null;
  });

  const isTrialing = computed(() => Boolean(trialEndsAt.value));

  const isTrialWithoutCard = computed(
    () => isTrialing.value && customAttributes.value.trial_state === 'no_card'
  );

  const hasTrialEnded = computed(
    () => customAttributes.value.trial_state === 'ended'
  );

  // A trial lasts until its first payment succeeds, so this includes a first payment that is past due.
  const isTrialAwaitingPayment = computed(
    () =>
      Boolean(customAttributes.value.trial_started_at) && !hasTrialEnded.value
  );

  const trialProgress = computed(() => {
    const startedAt = customAttributes.value.trial_started_at;
    if (!trialEndsAt.value || !startedAt) return 0;
    const start = new Date(startedAt).getTime();
    const total = trialEndsAt.value.getTime() - start;
    const used = now.value.getTime() - start;
    return Math.min(Math.max((used / total) * 100, 0), 100);
  });

  // Cancelling a trial keeps Stripe's status at `trialing` until it ends; only the cancel date shows it won't convert.
  const trialCancelsAt = computed(() => {
    const cancelsOn = customAttributes.value.subscription_cancels_on;
    return isTrialing.value && cancelsOn ? new Date(cancelsOn) : null;
  });

  const trialDaysLeft = computed(() => {
    if (!trialEndsAt.value) return 0;
    return Math.max(differenceInCalendarDays(trialEndsAt.value, now.value), 0);
  });

  const isTrialEndingSoon = computed(
    () =>
      isTrialing.value &&
      !trialCancelsAt.value &&
      trialDaysLeft.value <= TRIAL_ENDING_SOON_DAYS
  );

  return {
    isTrialing,
    isTrialWithoutCard,
    hasTrialEnded,
    isTrialAwaitingPayment,
    trialProgress,
    trialEndsAt,
    trialCancelsAt,
    trialDaysLeft,
    isTrialEndingSoon,
    trialPlanName: computed(() => customAttributes.value.plan_name),
  };
}
