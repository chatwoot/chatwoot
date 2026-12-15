<script setup>
import Select from 'dashboard/components-next/select/Select.vue';

defineProps({
  options: { type: Array, default: () => [] },
  placeholder: { type: String, default: '' },
  hasError: { type: Boolean, default: false },
  ariaLabel: { type: String, required: true },
  disabled: { type: Boolean, default: false },
});

const selected = defineModel({ type: String, default: '' });
</script>

<template>
  <Select
    v-model="selected"
    :options="options"
    :placeholder="placeholder"
    :aria-label="ariaLabel"
    :disabled="disabled"
    class="w-full min-w-0 [&>select]:w-full [&>select]:min-w-0 [&>select]:text-start [&>select]:truncate"
    :class="{ 'animate-shake': hasError }"
  />
</template>
