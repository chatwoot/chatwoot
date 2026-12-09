<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAddTrialCard } from 'dashboard/composables/useAddTrialCard';
import Icon from 'next/icon/Icon.vue';
import ButtonV4 from 'next/button/Button.vue';

const props = defineProps({
  // Copy lives under `${featurePrefix}.TRIAL_PAYWALL`: BADGE, TITLE, DESCRIPTION, FEATURES, BUTTON, NOTE and ASK_ADMIN.
  featurePrefix: {
    type: String,
    required: true,
  },
  icon: {
    type: String,
    default: 'i-woot-captain',
  },
});

const { t, tm, rt } = useI18n();
const { isAdmin } = useAdmin();
const { isOpeningCardForm, addCard } = useAddTrialCard();

const copy = key => t(`${props.featurePrefix}.TRIAL_PAYWALL.${key}`);
// FEATURES is optional; without it the card shows only the description.
const features = computed(() => {
  const messages = tm(`${props.featurePrefix}.TRIAL_PAYWALL.FEATURES`);
  return Array.isArray(messages) ? messages.map(feature => rt(feature)) : [];
});
</script>

<template>
  <div
    class="overflow-hidden w-full max-w-md rounded-2xl border shadow-lg border-n-weak bg-n-solid-1"
  >
    <div class="flex flex-col items-center px-6 pt-8 pb-6 text-center">
      <span
        class="flex justify-center items-center mb-4 rounded-2xl size-12 bg-n-iris-3 text-n-iris-11"
      >
        <Icon :icon="icon" class="size-6" />
      </span>
      <span
        class="py-0.5 px-2 mb-3 text-xs font-medium rounded-full bg-n-teal-3 text-n-teal-11"
      >
        {{ copy('BADGE') }}
      </span>
      <h3 class="mb-0 text-lg font-semibold text-n-slate-12">
        {{ copy('TITLE') }}
      </h3>
      <p class="mt-1.5 mb-0 max-w-xs text-sm text-n-slate-11">
        {{ copy('DESCRIPTION') }}
      </p>
      <ul
        v-if="features.length"
        class="mt-5 mb-0 space-y-2.5 text-start list-none ps-0"
      >
        <li
          v-for="feature in features"
          :key="feature"
          class="flex gap-2.5 items-start text-sm text-n-slate-12"
        >
          <Icon
            icon="i-lucide-circle-check"
            class="size-4 mt-0.5 shrink-0 text-n-teal-10"
          />
          <span>{{ feature }}</span>
        </li>
      </ul>
    </div>
    <div class="py-4 px-6 border-t border-n-weak bg-n-background">
      <template v-if="isAdmin">
        <ButtonV4
          blue
          solid
          md
          class="w-full"
          :is-loading="isOpeningCardForm"
          @click="addCard"
        >
          {{ copy('BUTTON') }}
        </ButtonV4>
        <p class="mt-2 mb-0 text-xs text-center text-n-slate-11">
          {{ copy('NOTE') }}
        </p>
      </template>
      <p v-else class="mb-0 text-sm text-center text-n-slate-11">
        {{ copy('ASK_ADMIN') }}
      </p>
    </div>
  </div>
</template>
