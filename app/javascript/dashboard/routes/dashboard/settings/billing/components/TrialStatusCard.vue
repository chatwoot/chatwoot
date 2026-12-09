<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { format } from 'date-fns';
import ButtonV4 from 'next/button/Button.vue';
import { useTrialStatus } from 'dashboard/composables/useTrialStatus';
import { TRIAL_MAX_SEATS } from 'dashboard/constants/billing';

const props = defineProps({
  isManaging: {
    type: Boolean,
    default: false,
  },
  seats: {
    type: Number,
    default: 0,
  },
  isUpdatingSeats: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['manage', 'addCard', 'updateSeats']);

const { t } = useI18n();
const {
  isTrialWithoutCard,
  trialProgress,
  trialEndsAt,
  trialCancelsAt,
  trialDaysLeft,
  isTrialEndingSoon,
  trialPlanName,
} = useTrialStatus();

// Seats are free to change until the trial ends; the first invoice bills whatever count is set then.
const seatCount = ref(props.seats);
watch(
  () => props.seats,
  seats => {
    seatCount.value = seats;
  }
);

const changeSeats = step => {
  seatCount.value = Math.min(
    Math.max(seatCount.value + step, 1),
    TRIAL_MAX_SEATS
  );
};

const endsOn = computed(() => format(trialEndsAt.value, 'dd MMM, yyyy'));

const title = computed(() =>
  t(
    'BILLING_SETTINGS.TRIAL.STATUS.TITLE',
    { plan: trialPlanName.value, days: trialDaysLeft.value },
    trialDaysLeft.value
  )
);

const description = computed(() => {
  if (isTrialWithoutCard.value) {
    return t('BILLING_SETTINGS.TRIAL.STATUS.DESCRIPTION_NO_CARD', {
      plan: trialPlanName.value,
      date: endsOn.value,
    });
  }
  if (trialCancelsAt.value) {
    return t('BILLING_SETTINGS.TRIAL.STATUS.DESCRIPTION_CANCELLED', {
      plan: trialPlanName.value,
      date: format(trialCancelsAt.value, 'dd MMM, yyyy'),
    });
  }
  return t('BILLING_SETTINGS.TRIAL.STATUS.DESCRIPTION', {
    date: endsOn.value,
  });
});
</script>

<template>
  <div
    class="rounded-xl shadow-sm border bg-n-solid-2 p-5 space-y-4"
    :class="isTrialEndingSoon ? 'border-n-amber-7' : 'border-n-weak'"
  >
    <div class="flex flex-wrap items-start justify-between gap-4">
      <div class="max-w-xl">
        <span class="text-base font-medium text-n-slate-12">{{ title }}</span>
        <p class="text-sm mt-1 text-n-slate-11">{{ description }}</p>
      </div>
      <ButtonV4
        v-if="isTrialWithoutCard"
        sm
        solid
        blue
        :is-loading="isManaging"
        @click="emit('addCard')"
      >
        {{ t('BILLING_SETTINGS.TRIAL.STATUS.ADD_CARD') }}
      </ButtonV4>
      <ButtonV4
        v-else
        sm
        outline
        slate
        :is-loading="isManaging"
        @click="emit('manage')"
      >
        {{
          trialCancelsAt
            ? t('BILLING_SETTINGS.TRIAL.STATUS.MANAGE_CANCELLED')
            : t('BILLING_SETTINGS.TRIAL.STATUS.MANAGE')
        }}
      </ButtonV4>
    </div>
    <div
      v-if="!trialCancelsAt"
      class="flex flex-wrap gap-3 justify-between items-center py-3 border-t border-n-weak"
    >
      <div>
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('BILLING_SETTINGS.TRIAL.STATUS.SEATS.LABEL') }}
        </span>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('BILLING_SETTINGS.TRIAL.STATUS.SEATS.HELP') }}
        </p>
      </div>
      <div class="flex gap-2 items-center">
        <div class="flex items-center rounded-lg border border-n-weak">
          <ButtonV4
            icon="i-lucide-minus"
            xs
            ghost
            slate
            :disabled="seatCount <= 1"
            :aria-label="t('BILLING_SETTINGS.TRIAL.STATUS.SEATS.DECREASE')"
            @click="changeSeats(-1)"
          />
          <span
            class="w-8 text-sm font-medium tabular-nums text-center text-n-slate-12"
          >
            {{ seatCount }}
          </span>
          <ButtonV4
            icon="i-lucide-plus"
            xs
            ghost
            slate
            :disabled="seatCount >= TRIAL_MAX_SEATS"
            :aria-label="t('BILLING_SETTINGS.TRIAL.STATUS.SEATS.INCREASE')"
            @click="changeSeats(1)"
          />
        </div>
        <ButtonV4
          sm
          faded
          slate
          :disabled="seatCount === seats"
          :is-loading="isUpdatingSeats"
          @click="emit('updateSeats', seatCount)"
        >
          {{ t('BILLING_SETTINGS.TRIAL.STATUS.SEATS.UPDATE') }}
        </ButtonV4>
      </div>
    </div>
    <progress
      :value="trialProgress"
      max="100"
      class="block w-full h-1.5 overflow-hidden rounded-full appearance-none bg-n-slate-4 [&::-webkit-progress-bar]:bg-n-slate-4"
      :class="
        isTrialEndingSoon
          ? '[&::-webkit-progress-value]:bg-n-amber-9 [&::-moz-progress-bar]:bg-n-amber-9'
          : '[&::-webkit-progress-value]:bg-n-brand [&::-moz-progress-bar]:bg-n-brand'
      "
    />
  </div>
</template>
