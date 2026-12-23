<script setup>
import { computed } from 'vue';

const props = defineProps({
  title: { type: String, default: '' },
  payments: { type: Array, default: () => [] },
  options: { type: Array, default: () => [] },
});

const emit = defineEmits(['optionSelect']);

const rows = computed(() =>
  props.options.map(option => ({
    option,
    payment: props.payments.find(payment => payment.value === option.value),
  }))
);
</script>

<template>
  <div
    class="!flex flex-col gap-3 w-full !max-w-sm !p-4 chat-bubble agent bg-n-background dark:bg-n-solid-3 text-n-slate-12"
  >
    <span class="text-sm font-medium text-n-slate-12">{{ title }}</span>
    <ul
      class="overflow-hidden p-0 m-0 list-none rounded-xl outline outline-1 -outline-offset-1 outline-n-weak dark:bg-n-alpha-2"
    >
      <li
        v-for="{ option, payment } in rows"
        :key="option.value"
        class="border-0 border-b border-solid border-n-weak last:border-b-0"
      >
        <button
          type="button"
          class="flex gap-2.5 items-center p-3 w-full bg-transparent rounded-none border-0 cursor-pointer text-start hover:bg-n-alpha-2"
          @click="emit('optionSelect', option)"
        >
          <span v-if="payment" class="flex flex-col flex-1 min-w-0 text-sm">
            <span
              class="flex gap-2 justify-between font-medium text-n-slate-12"
            >
              <span class="min-w-0 break-words">
                {{ payment.description || payment.amount }}
              </span>
              <span
                v-if="payment.description"
                class="whitespace-nowrap tabular-nums"
              >
                {{ payment.amount }}
              </span>
            </span>
            <span class="text-n-slate-11">{{ payment.date }}</span>
          </span>
          <span
            v-else
            class="flex-1 min-w-0 text-sm font-medium text-n-slate-12"
          >
            {{ option.title }}
          </span>
          <span
            class="i-lucide-chevron-right size-4 shrink-0 text-n-slate-10 rtl:rotate-180"
            aria-hidden="true"
          />
        </button>
      </li>
    </ul>
  </div>
</template>
