<script setup>
import { computed } from 'vue';
import { useClipboard } from '@vueuse/core';

import Button from 'dashboard/components-next/button/Button.vue';
import ListAttribute from 'dashboard/components-next/CustomAttributes/ListAttribute.vue';
import CheckboxAttribute from 'dashboard/components-next/CustomAttributes/CheckboxAttribute.vue';
import DateAttribute from 'dashboard/components-next/CustomAttributes/DateAttribute.vue';
import OtherAttribute from 'dashboard/components-next/CustomAttributes/OtherAttribute.vue';

const props = defineProps({
  attribute: { type: Object, required: true },
  isEditingView: { type: Boolean, default: false },
  draggable: { type: Boolean, default: false },
});

const emit = defineEmits(['update', 'delete']);

const EDITORS = {
  list: ListAttribute,
  checkbox: CheckboxAttribute,
  date: DateAttribute,
};

const { copy, copied } = useClipboard();

const editor = computed(
  () => EDITORS[props.attribute.attributeDisplayType] || OtherAttribute
);
</script>

<template>
  <div class="group/attribute relative flex items-start w-full gap-x-2 min-h-8">
    <span
      v-if="draggable"
      :title="$t('CONVERSATION_SIDEBAR.PANEL.REORDER')"
      class="attribute-handle absolute top-2 -start-3.5 size-3.5 cursor-grab text-n-slate-9 opacity-0 transition-opacity duration-150 group-hover/attribute:opacity-100 i-lucide-grip-vertical"
    />
    <span
      v-tooltip.top="{
        content:
          attribute.attributeDescription || attribute.attributeDisplayName,
        delay: { show: 400, hide: 0 },
      }"
      class="min-w-[6.5rem] my-1.5 text-sm break-words line-clamp-2 text-n-slate-11"
    >
      {{ attribute.attributeDisplayName }}
    </span>
    <div
      v-if="attribute.static"
      class="flex items-center flex-auto min-w-0 gap-2 min-h-8"
    >
      <a
        v-if="attribute.href"
        :href="attribute.href"
        target="_blank"
        rel="noopener noreferrer nofollow"
        class="min-w-0 text-sm truncate text-n-blue-11 hover:underline"
        :title="attribute.value"
      >
        {{ attribute.value }}
      </a>
      <span
        v-else
        class="min-w-0 text-sm truncate text-n-slate-12"
        :title="attribute.value"
      >
        {{ attribute.value }}
      </span>
      <Button
        v-if="attribute.copyable"
        ghost
        slate
        xs
        :icon="copied ? 'i-lucide-check' : 'i-lucide-copy'"
        class="flex-shrink-0 opacity-0 group-hover/attribute:opacity-100 focus-visible:opacity-100"
        :aria-label="$t('CUSTOM_ATTRIBUTES.ACTIONS.COPY')"
        @click="copy(attribute.value)"
      />
    </div>
    <div
      v-else
      class="flex-auto min-w-0"
      :class="{
        '[&_.font-medium]:font-normal [&_.py-2]:py-0 [&_.text-n-slate-11]:text-n-slate-10 group-hover/attribute:[&_.text-n-slate-11]:text-n-slate-12':
          !isEditingView,
      }"
    >
      <component
        :is="editor"
        class="min-h-8"
        :attribute="attribute"
        :is-editing-view="isEditingView"
        @update="emit('update', $event)"
        @delete="emit('delete')"
      />
    </div>
  </div>
</template>
