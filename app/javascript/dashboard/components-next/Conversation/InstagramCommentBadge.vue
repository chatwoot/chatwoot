<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';
</script>

<template>
  <span
    v-tooltip="$t('CONVERSATION.INSTAGRAM_COMMENT.TOOLTIP')"
    class="inline-flex items-center flex-shrink-0 gap-1 h-5 px-1.5 rounded-md border border-n-iris-6 bg-n-iris-3 text-n-iris-11 text-label-small leading-none normal-case"
  >
    <Icon icon="i-lucide-message-square-text" class="size-3.5 flex-shrink-0" />
    {{ $t('CONVERSATION.INSTAGRAM_COMMENT.BADGE') }}
  </span>
</template>
