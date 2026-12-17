<script setup>
defineProps({
  label: { type: String, required: true },
  alignTop: { type: Boolean, default: false },
});
</script>

<template>
  <div
    class="grid grid-cols-[6.5rem_minmax(0,1fr)] gap-x-2 min-h-8"
    :class="alignTop ? 'items-start' : 'items-center'"
  >
    <span
      class="text-sm truncate text-n-slate-11"
      :class="{ 'leading-8': alignTop }"
      :title="label"
    >
      {{ label }}
    </span>
    <div
      class="flex min-w-0 gap-1"
      :class="alignTop ? 'items-start' : 'items-center'"
    >
      <slot />
    </div>
  </div>
</template>
