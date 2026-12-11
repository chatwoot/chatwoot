<script setup>
defineProps({
  rows: { type: Number, default: 2 },
});
</script>

<template>
  <div
    class="flex flex-col gap-3 py-2 motion-safe:animate-pulse"
    aria-hidden="true"
  >
    <div v-for="row in rows" :key="row" class="flex flex-col gap-1.5">
      <span class="w-2/5 h-3 rounded bg-n-alpha-2" />
      <span class="h-3 rounded bg-n-alpha-2" />
    </div>
  </div>
</template>
