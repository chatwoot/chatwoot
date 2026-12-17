<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';

defineProps({
  suggested: { type: Object, required: true },
});

const emit = defineEmits(['accept', 'reject']);
</script>

<template>
  <div class="flex items-center min-w-0 gap-0.5 motion-safe:animate-fade-in">
    <Icon
      icon="i-lucide-arrow-right"
      class="flex-shrink-0 size-3 text-n-iris-9"
    />
    <div
      class="inline-flex items-center h-6 min-w-0 text-xs font-medium border rounded pe-1 border-n-iris-6 bg-n-iris-2 text-n-slate-12 transition-colors duration-150 hover:bg-n-iris-3 hover:border-n-iris-7"
    >
      <button
        v-tooltip.top="$t('CONVERSATION.SUGGESTIONS.APPLY_HINT')"
        type="button"
        class="flex items-center h-full min-w-0 gap-1 px-1 py-0 text-xs rounded-sm outline-none focus-visible:outline-2 focus-visible:outline-n-brand focus-visible:-outline-offset-2"
        @click="emit('accept')"
      >
        <Icon :icon="suggested.icon" class="flex-shrink-0 size-3" />
        <span class="min-w-0 truncate">{{ suggested.name }}</span>
      </button>
      <button
        v-tooltip.top="$t('CONVERSATION.SUGGESTIONS.REJECT')"
        type="button"
        class="flex items-center justify-center p-0 rounded-sm outline-none text-n-slate-11 transition-colors hover:bg-n-iris-4 hover:text-n-slate-12 focus-visible:outline-2 focus-visible:outline-n-brand focus-visible:outline-offset-0"
        @click="emit('reject')"
      >
        <Icon icon="i-lucide-x" class="size-3" />
      </button>
    </div>
  </div>
</template>
