<script setup>
import UnverifiedVisitorPopover from 'dashboard/components-next/Conversation/UnverifiedVisitorPopover.vue';
</script>

<template>
  <UnverifiedVisitorPopover>
    <template #default="{ isOpen }">
      <button
        type="button"
        class="flex items-center gap-1.5 p-0 bg-transparent border-0 cursor-help text-label-small transition-colors"
        :class="
          isOpen ? 'text-n-slate-12' : 'text-n-slate-11 hover:text-n-slate-12'
        "
      >
        <span
          class="i-lucide-shield-alert size-3.5 flex-shrink-0 text-n-amber-10"
        />
        <span class="truncate">
          {{ $t('CONVERSATION.UNVERIFIED_VISITOR.SIDEBAR_LABEL') }}
        </span>
      </button>
    </template>
  </UnverifiedVisitorPopover>
</template>
