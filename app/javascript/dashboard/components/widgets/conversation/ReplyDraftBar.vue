<script setup>
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  draft: {
    type: String,
    required: true,
  },
  // The editor already shows the draft as its placeholder
  isPlaceholder: {
    type: Boolean,
    default: false,
  },
  // The agent has typed nothing yet, so the draft can go straight into the editor
  canApply: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['use', 'view', 'dismiss']);

const { t } = useI18n();

const onPrimaryAction = () => {
  if (props.canApply) emit('use');
  else emit('view');
};
</script>

<template>
  <div
    class="flex items-start gap-2 mb-2 text-xs leading-5 text-n-iris-11"
    data-testid="reply-draft-bar"
  >
    <span class="flex h-5 shrink-0 items-center">
      <span class="i-ph-sparkle-fill size-3.5" />
    </span>
    <span dir="auto" class="flex-1 min-w-0 line-clamp-2">
      <span class="font-medium me-1">
        {{ t('CONVERSATION.REPLYBOX.REPLY_DRAFT.READY') }}
      </span>
      <span v-if="!isPlaceholder" class="text-n-slate-11">{{ draft }}</span>
    </span>
    <NextButton
      :label="
        canApply
          ? t('CONVERSATION.REPLYBOX.REPLY_DRAFT.USE')
          : t('CONVERSATION.REPLYBOX.REPLY_DRAFT.VIEW')
      "
      xs
      faded
      slate
      class="shrink-0"
      @click="onPrimaryAction"
    />
    <NextButton
      icon="i-lucide-x"
      xs
      ghost
      slate
      class="shrink-0"
      :aria-label="t('CONVERSATION.REPLYBOX.REPLY_DRAFT.DISMISS')"
      @click="emit('dismiss')"
    />
  </div>
</template>
