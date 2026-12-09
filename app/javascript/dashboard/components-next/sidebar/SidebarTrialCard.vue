<script setup>
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { format } from 'date-fns';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useTrialStatus } from 'dashboard/composables/useTrialStatus';
import Icon from 'next/icon/Icon.vue';

const router = useRouter();
const { t } = useI18n();
const { accountId } = useAccount();
const { isAdmin } = useAdmin();
const {
  isTrialing,
  isTrialWithoutCard,
  trialEndsAt,
  trialCancelsAt,
  trialDaysLeft,
  trialProgress,
  isTrialEndingSoon,
  trialPlanName,
} = useTrialStatus();

const isBillingPage = computed(
  () => router.currentRoute.value.name === 'billing_settings_index'
);

const title = computed(() =>
  t('SIDEBAR.TRIAL.TITLE', { plan: trialPlanName.value })
);

const daysLeft = computed(() =>
  t(
    'SIDEBAR.TRIAL.DAYS_LEFT',
    { days: trialDaysLeft.value },
    trialDaysLeft.value
  )
);

const tooltip = computed(() => {
  if (isTrialWithoutCard.value) return t('SIDEBAR.TRIAL.TOOLTIP_NO_CARD');
  if (trialCancelsAt.value) {
    return t('SIDEBAR.TRIAL.TOOLTIP_CANCELLED', {
      date: format(trialCancelsAt.value, 'dd MMM'),
    });
  }
  return t('SIDEBAR.TRIAL.TOOLTIP', {
    date: format(trialEndsAt.value, 'dd MMM'),
  });
});

// Amber once the trial nears its end, so the card reads as a reminder rather than a status.
const tone = computed(() => {
  if (isTrialEndingSoon.value) {
    return { icon: 'i-lucide-hourglass', text: 'text-n-amber-11' };
  }
  if (isTrialWithoutCard.value) {
    return { icon: 'i-lucide-credit-card', text: 'text-n-brand' };
  }
  return { icon: 'i-lucide-sparkles', text: 'text-n-teal-11' };
});

// The ring around the icon fills as the trial runs.
const RING_RADIUS = 12;
const RING_CIRCUMFERENCE = 2 * Math.PI * RING_RADIUS;
const ringOffset = computed(
  () => RING_CIRCUMFERENCE * (1 - trialProgress.value / 100)
);

const openBilling = () => {
  router.push({
    name: 'billing_settings_index',
    params: { accountId: accountId.value },
  });
};
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div v-if="isTrialing && isAdmin && !isBillingPage" class="z-10 px-2 w-full">
    <button
      v-tooltip.top="tooltip"
      type="button"
      class="flex gap-2.5 items-center px-2.5 py-2 w-full rounded-lg border shadow-sm transition-colors text-start bg-n-card dark:bg-n-solid-1 hover:bg-n-alpha-1"
      :class="isTrialEndingSoon ? 'border-n-amber-7' : 'border-n-weak'"
      @click="openBilling"
    >
      <span
        class="flex relative flex-shrink-0 justify-center items-center size-7"
        :class="tone.text"
      >
        <svg viewBox="0 0 28 28" class="absolute inset-0 -rotate-90 size-7">
          <circle
            cx="14"
            cy="14"
            :r="RING_RADIUS"
            fill="none"
            stroke-width="2.5"
            class="stroke-current text-n-slate-4"
          />
          <circle
            cx="14"
            cy="14"
            :r="RING_RADIUS"
            fill="none"
            stroke-width="2.5"
            stroke-linecap="round"
            class="transition-all stroke-current"
            :stroke-dasharray="RING_CIRCUMFERENCE"
            :stroke-dashoffset="ringOffset"
          />
        </svg>
        <Icon :icon="tone.icon" class="size-3.5" />
      </span>
      <span class="flex flex-col flex-1 min-w-0">
        <span class="text-xs font-medium truncate text-n-slate-12">
          {{ title }}
        </span>
        <span class="text-xs truncate" :class="tone.text">
          {{ daysLeft }}
        </span>
      </span>
    </button>
  </div>
</template>
