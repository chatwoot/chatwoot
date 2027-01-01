<script setup>
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAddTrialCard } from 'dashboard/composables/useAddTrialCard';
import Icon from 'next/icon/Icon.vue';
import ButtonV4 from 'next/button/Button.vue';

defineProps({
  title: {
    type: String,
    required: true,
  },
  description: {
    type: String,
    required: true,
  },
  buttonLabel: {
    type: String,
    required: true,
  },
});

const { isAdmin } = useAdmin();
const { isOpeningCardForm, addCard } = useAddTrialCard();
</script>

<template>
  <div
    class="flex flex-wrap gap-3 items-center p-3 rounded-lg bg-n-blue-2 outline outline-1 -outline-offset-1 outline-n-blue-4"
  >
    <span
      class="flex justify-center items-center rounded-lg size-8 shrink-0 bg-n-blue-3 text-n-blue-11"
    >
      <Icon icon="i-lucide-credit-card" class="size-4" />
    </span>
    <div class="flex-1 min-w-0">
      <p class="mb-0 text-sm font-medium text-n-slate-12">{{ title }}</p>
      <p class="mb-0 text-xs text-n-slate-11">{{ description }}</p>
    </div>
    <ButtonV4
      v-if="isAdmin"
      sm
      solid
      blue
      :is-loading="isOpeningCardForm"
      @click="addCard"
    >
      {{ buttonLabel }}
    </ButtonV4>
  </div>
</template>
