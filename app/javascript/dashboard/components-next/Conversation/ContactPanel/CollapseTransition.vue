<script setup>
import { ref, watch } from 'vue';
import { useTimeoutFn } from '@vueuse/core';

const props = defineProps({
  isOpen: { type: Boolean, default: false },
});

const COLLAPSE_DURATION_MS = 200;

const isClipped = ref(!props.isOpen);

const { start: unclipWhenSettled, stop: cancelUnclip } = useTimeoutFn(
  () => {
    isClipped.value = false;
  },
  COLLAPSE_DURATION_MS,
  { immediate: false }
);

watch(
  () => props.isOpen,
  isOpen => {
    cancelUnclip();
    isClipped.value = true;
    if (isOpen) unclipWhenSettled();
  }
);
</script>

<template>
  <div
    class="grid grid-cols-1 transition-[grid-template-rows] duration-200 ease-out motion-reduce:transition-none"
    :class="isOpen ? 'grid-rows-[1fr]' : 'grid-rows-[0fr]'"
  >
    <div
      class="min-h-0 px-4 -mx-4"
      :class="{ 'overflow-hidden': isClipped }"
      :inert="!isOpen"
    >
      <slot />
    </div>
  </div>
</template>
