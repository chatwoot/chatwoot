<script setup>
import { ref, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import NextButton from 'dashboard/components-next/button/Button.vue';
import InlineInput from 'dashboard/components-next/inline-input/InlineInput.vue';

const props = defineProps({
  href: {
    type: String,
    default: '',
  },
  icon: {
    type: String,
    required: true,
  },
  value: {
    type: String,
    default: '',
  },
  showCopy: {
    type: Boolean,
    default: false,
  },
  editable: {
    type: Boolean,
    default: false,
  },
  title: {
    type: String,
    default: '',
  },
});

const emit = defineEmits(['update']);

const { t } = useI18n();
const isEditing = ref(false);
const editValue = ref('');
const editInput = ref(null);

const onCopy = async () => {
  await copyTextToClipboard(props.value);
  useAlert(t('CONTACT_PANEL.COPY_SUCCESSFUL'));
};

const startEditing = async () => {
  editValue.value = props.value || '';
  isEditing.value = true;
  await nextTick();
  editInput.value?.focus();
};

const saveEdit = () => {
  if (!isEditing.value) return;
  isEditing.value = false;
  const trimmed = editValue.value.trim();
  if (trimmed !== (props.value || '')) {
    emit('update', trimmed);
  }
};

const cancelEdit = () => {
  isEditing.value = false;
};
</script>

<template>
  <div class="group/row flex items-center w-full min-w-0 h-6 gap-2">
    <span class="size-4 flex-shrink-0 text-n-slate-10" :class="icon" />

    <InlineInput
      v-if="isEditing"
      ref="editInput"
      v-model="editValue"
      :placeholder="title"
      @enter-press="saveEdit"
      @escape-press="cancelEdit"
      @blur="saveEdit"
    />

    <template v-else>
      <component
        :is="href && value ? 'a' : 'span'"
        :href="href && value ? href : undefined"
        :title="value || undefined"
        dir="auto"
        class="min-w-0 text-sm truncate text-n-slate-11"
        :class="{ 'hover:underline': href && value }"
      >
        <!-- Keep this span: without it, the text goes stale after Chrome translates the page. -->
        <span>{{ value || $t('CONTACT_PANEL.NOT_AVAILABLE') }}</span>
      </component>
      <slot v-if="value" />
      <NextButton
        v-if="showCopy && value"
        ghost
        xs
        slate
        class="-ms-1"
        icon="i-lucide-clipboard"
        @click="onCopy"
      />
      <NextButton
        v-if="editable"
        ghost
        xs
        slate
        class="-ms-1 opacity-0 transition-opacity group-hover/row:opacity-100 focus-visible:opacity-100"
        icon="i-lucide-pencil"
        @click="startEditing"
      />
    </template>
  </div>
</template>
