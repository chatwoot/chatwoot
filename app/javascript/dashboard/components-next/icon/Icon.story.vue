<script setup>
import { h } from 'vue';
import Icon from './Icon.vue';

const iconClasses = [
  'i-lucide-inbox',
  'i-lucide-message-circle',
  'i-lucide-phone',
  'i-lucide-tag',
  'i-lucide-zap',
  'i-woot-captain',
  'i-woot-whatsapp',
  'i-logos-whatsapp-icon',
  'i-ri-global-fill',
];

const sizes = [
  { size: 'size-4', color: 'text-n-slate-11' },
  { size: 'size-6', color: 'text-n-blue-11' },
  { size: 'size-8', color: 'text-n-teal-11' },
  { size: 'size-10', color: 'text-n-ruby-11' },
];

const availabilityIcons = [
  {
    label: 'Online',
    icon: h('span', { class: 'size-3 rounded-full bg-n-teal-9' }),
  },
  {
    label: 'Busy',
    icon: h('span', { class: 'size-3 rounded-full bg-n-amber-9' }),
  },
  {
    label: 'Offline',
    icon: h('span', { class: 'size-3 rounded-full bg-n-slate-9' }),
  },
];
</script>

<template>
  <Story
    title="Components/Icons/Icon"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant title="Icon class names">
      <div class="grid grid-cols-3 gap-4 p-4 bg-n-background">
        <div
          v-for="iconClass in iconClasses"
          :key="iconClass"
          class="flex flex-col items-center gap-2"
        >
          <Icon :icon="iconClass" class="size-6 text-n-slate-12" />
          <span class="text-xs text-n-slate-11">{{ iconClass }}</span>
        </div>
      </div>
    </Variant>

    <Variant title="Sizes and colours">
      <div class="flex items-end gap-4 p-4 bg-n-background">
        <Icon
          v-for="item in sizes"
          :key="item.size"
          icon="i-lucide-message-circle"
          :class="[item.size, item.color]"
        />
      </div>
    </Variant>

    <Variant title="VNode as icon">
      <div class="flex items-center gap-6 p-4 bg-n-background">
        <div
          v-for="item in availabilityIcons"
          :key="item.label"
          class="flex items-center gap-2 text-sm text-n-slate-12"
        >
          <Icon :icon="item.icon" />
          {{ item.label }}
        </div>
      </div>
    </Variant>
  </Story>
</template>
