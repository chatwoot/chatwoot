<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CollapseTransition from './CollapseTransition.vue';

defineProps({
  title: { type: String, required: true },
  count: { type: [Number, String], default: null },
  isCollapsed: { type: Boolean, default: false },
});

const emit = defineEmits(['toggle']);
</script>

<template>
  <section
    class="group/section px-4 pt-1.5 border-t border-n-weak bg-n-surface-2 transition-[padding] duration-200 ease-out"
    :class="isCollapsed ? 'pb-1.5' : 'pb-2.5'"
  >
    <header
      class="sticky z-[1] flex items-center gap-2 px-4 -mx-4 h-9 top-11 bg-n-surface-2 cursor-pointer"
      @click="emit('toggle')"
    >
      <span
        :title="$t('CONVERSATION_SIDEBAR.PANEL.REORDER')"
        class="section-handle absolute start-0.5 size-3.5 cursor-grab text-n-slate-9 opacity-0 transition-opacity duration-150 group-hover/section:opacity-100 i-lucide-grip-vertical"
        @click.stop
      />
      <button
        type="button"
        class="flex items-center min-w-0 gap-1.5 p-0 rounded outline-none focus-visible:ring-1 focus-visible:ring-n-brand"
        :aria-expanded="!isCollapsed"
      >
        <h3 class="my-0 text-sm font-medium truncate text-n-slate-12">
          {{ title }}
        </h3>
        <span
          v-if="count !== null"
          class="text-xs tabular-nums text-n-slate-10"
        >
          {{ count }}
        </span>
        <Icon
          icon="i-lucide-chevron-down"
          class="flex-shrink-0 size-3.5 text-n-slate-10 transition-[transform,opacity] duration-200 ease-out group-hover/section:opacity-100"
          :class="isCollapsed ? '-rotate-90 rtl:rotate-90' : 'opacity-0'"
        />
      </button>
      <div
        v-if="!isCollapsed"
        class="flex items-center ms-auto -me-1.5 cursor-default"
        @click.stop
      >
        <slot name="action" />
      </div>
    </header>
    <CollapseTransition :is-open="!isCollapsed">
      <slot />
    </CollapseTransition>
  </section>
</template>
