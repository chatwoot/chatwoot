<script setup>
import { ref } from 'vue';
import { useTimeoutFn } from '@vueuse/core';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import InlineInput from 'dashboard/components-next/inline-input/InlineInput.vue';

const props = defineProps({
  icon: { type: String, required: true },
  label: { type: String, required: true },
  value: { type: String, default: '' },
  href: { type: String, default: '' },
  editable: { type: Boolean, default: false },
  copyable: { type: Boolean, default: false },
  addLabel: { type: String, default: '' },
});

const emit = defineEmits(['update']);

const COPIED_FEEDBACK_MS = 1300;

const isEditing = ref(false);
const editedValue = ref('');
const isCopied = ref(false);

const { start: resetCopied } = useTimeoutFn(
  () => {
    isCopied.value = false;
  },
  COPIED_FEEDBACK_MS,
  { immediate: false }
);

const startEditing = () => {
  editedValue.value = props.value || '';
  isEditing.value = true;
};

const save = () => {
  if (!isEditing.value) return;
  isEditing.value = false;
  const value = editedValue.value.trim();
  if (value !== (props.value || '')) emit('update', value);
};

const cancel = () => {
  isEditing.value = false;
};

const copy = async () => {
  await copyTextToClipboard(props.value);
  isCopied.value = true;
  resetCopied();
};
</script>

<template>
  <div
    v-tooltip.left="{ content: label, delay: { show: 600, hide: 0 } }"
    class="group/field flex items-center h-7 min-w-0 gap-2.5 px-2 -mx-2 text-sm rounded-lg transition-colors duration-150 hover:bg-n-alpha-1 dark:hover:bg-n-alpha-2"
  >
    <Icon :icon="icon" class="flex-shrink-0 size-4 text-n-slate-10" />
    <InlineInput
      v-if="isEditing"
      v-model="editedValue"
      :placeholder="label"
      focus-on-mount
      class="flex-1"
      @enter-press="save"
      @escape-press="cancel"
      @blur="save"
    />
    <template v-else>
      <div v-if="value" class="flex items-center flex-1 min-w-0 gap-1.5">
        <a
          v-if="href"
          :href="href"
          class="min-w-0 truncate text-n-slate-12 hover:text-n-blue-11"
        >
          {{ value }}
        </a>
        <span v-else class="min-w-0 truncate text-n-slate-12">{{ value }}</span>
        <slot />
      </div>
      <button
        v-else-if="editable"
        type="button"
        class="flex-1 min-w-0 p-0 truncate text-start text-n-slate-10 hover:text-n-slate-12"
        @click="startEditing"
      >
        {{ addLabel }}
      </button>
      <span v-else class="flex-1 min-w-0 truncate text-n-slate-10">
        {{ $t('CONTACT_PANEL.NOT_AVAILABLE') }}
      </span>
      <div
        v-if="value"
        class="flex items-center gap-0.5 -me-1 transition-opacity duration-150 group-hover/field:opacity-100 focus-within:opacity-100"
        :class="{ 'opacity-0': !isCopied }"
      >
        <Button
          v-if="copyable"
          ghost
          xs
          :color="isCopied ? 'teal' : 'slate'"
          :icon="isCopied ? 'i-lucide-check' : 'i-lucide-copy'"
          :aria-label="$t('CUSTOM_ATTRIBUTES.ACTIONS.COPY')"
          @click="copy"
        />
        <Button
          v-if="editable"
          ghost
          slate
          xs
          icon="i-lucide-pencil"
          :aria-label="$t('CONTACT_PANEL.CLICK_TO_EDIT')"
          @click="startEditing"
        />
      </div>
    </template>
  </div>
</template>
