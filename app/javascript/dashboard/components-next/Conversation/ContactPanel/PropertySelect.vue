<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';

const props = defineProps({
  title: { type: String, required: true },
  label: { type: String, default: '' },
  icon: { type: String, default: '' },
  menuItems: { type: Array, required: true },
  showSearch: { type: Boolean, default: false },
  keepOpenOnSelect: { type: Boolean, default: false },
  strikethrough: { type: Boolean, default: false },
});

const emit = defineEmits(['select']);

const onAction = (item, hide) => {
  emit('select', item);
  if (!props.keepOpenOnSelect) hide();
};
</script>

<template>
  <Popover align="start" class="max-w-full min-w-0 -ms-2">
    <template #default="{ isOpen }">
      <button
        v-tooltip.top="{ content: title, delay: { show: 600, hide: 0 } }"
        type="button"
        class="inline-flex items-center h-7 max-w-full min-w-0 gap-1.5 px-2 text-sm rounded-lg outline-none transition-[background-color,transform] duration-150 ease-out hover:bg-n-alpha-2 active:scale-[0.97] focus-visible:ring-1 focus-visible:ring-n-brand"
        :class="{ 'bg-n-alpha-2': isOpen }"
        :aria-label="title"
      >
        <slot name="leading">
          <Icon
            v-if="icon"
            :icon="icon"
            class="flex-shrink-0 size-4 text-n-slate-11"
            :class="{ 'opacity-60': strikethrough }"
          />
        </slot>
        <span
          v-if="label || !$slots.leading"
          class="min-w-0 truncate"
          :class="[
            label && !strikethrough ? 'text-n-slate-12' : 'text-n-slate-10',
            { 'line-through': strikethrough },
          ]"
        >
          {{ label || $t('CONVERSATION_SIDEBAR.PANEL.NONE') }}
        </span>
      </button>
    </template>
    <template #content="{ hide }">
      <DropdownMenu
        :menu-items="menuItems"
        :show-search="showSearch"
        class="w-64 !static !shadow-none !outline-none max-h-80 origin-top motion-safe:animate-scale-in"
        @action="onAction($event, hide)"
      >
        <template v-if="$slots.thumbnail" #thumbnail="{ item }">
          <slot name="thumbnail" :item="item" />
        </template>
      </DropdownMenu>
    </template>
  </Popover>
</template>
