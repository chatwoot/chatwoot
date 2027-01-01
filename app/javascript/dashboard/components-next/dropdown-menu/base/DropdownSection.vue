<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';

defineProps({
  title: {
    type: String,
    default: '',
  },
  icon: {
    type: String,
    default: '',
  },
  height: {
    type: String,
    default: 'max-h-96',
  },
});
</script>

<template>
  <div class="-mx-2 n-dropdown-section">
    <div
      v-if="title"
      class="flex items-center gap-1.5 px-4 mb-3 mt-1 leading-4 font-medium tracking-[0.2px] text-n-slate-10 text-xs"
    >
      <Icon v-if="icon" :icon="icon" class="size-3.5 shrink-0" />
      {{ title }}
    </div>
    <ul
      class="gap-2 grid reset-base list-none px-2 overflow-y-auto"
      :class="height"
    >
      <slot />
    </ul>
  </div>
</template>
