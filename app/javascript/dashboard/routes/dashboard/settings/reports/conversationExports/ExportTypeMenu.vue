<script setup>
import { computed, ref } from 'vue';
import { vOnClickOutside } from '@vueuse/components';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';

const props = defineProps({ conversations: { type: Boolean, default: false } });
const emit = defineEmits(['select']);
const { t } = useI18n();
const open = ref(false);
const trigger = ref(null);
const items = computed(() => {
  const contacts = {
    action: 'contacts',
    label: t('DATA_IMPORTS.TYPES.CONTACTS'),
  };
  return props.conversations
    ? [
        contacts,
        {
          action: 'conversations',
          label: t('DATA_IMPORTS.TYPES.CONVERSATIONS'),
        },
      ]
    : [contacts];
});
const close = () => {
  open.value = false;
};
const closeWithFocus = () => {
  if (!open.value) return;
  close();
  trigger.value.$el.focus();
};
const select = ({ action }) => {
  close();
  emit('select', action);
};
</script>

<template>
  <div
    v-on-click-outside="close"
    class="relative"
    @keydown.esc="closeWithFocus"
  >
    <Button
      ref="trigger"
      :aria-expanded="open"
      :label="$t('CONVERSATION_EXPORT.EXPORT')"
      icon="i-lucide-chevron-down"
      size="sm"
      @click="open = !open"
    />
    <DropdownMenu
      v-if="open"
      class="absolute end-0 z-30 mt-1 w-48"
      :menu-items="items"
      @action="select"
    />
  </div>
</template>
