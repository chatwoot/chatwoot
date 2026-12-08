<script setup>
import Popover from 'dashboard/components-next/popover/Popover.vue';

defineProps({
  align: {
    type: String,
    default: 'start',
  },
});
</script>

<template>
  <span class="inline-flex" @click.stop>
    <Popover :align="align">
      <template #default="{ isOpen }">
        <slot :is-open="isOpen" />
      </template>
      <template #content>
        <div class="flex flex-col gap-2 p-4 w-80 text-start">
          <div class="flex items-center gap-1.5 text-n-amber-11">
            <span class="i-lucide-shield-alert size-3.5 flex-shrink-0" />
            <span class="text-xs leading-5 font-medium">
              {{ $t('CONVERSATION.UNVERIFIED_VISITOR.TITLE') }}
            </span>
          </div>
          <p class="m-0 text-xs leading-5 text-n-slate-11">
            {{ $t('CONVERSATION.UNVERIFIED_VISITOR.DESCRIPTION') }}
          </p>
          <p class="m-0 text-xs leading-5 text-n-slate-12">
            {{ $t('CONVERSATION.UNVERIFIED_VISITOR.ADVICE') }}
          </p>
        </div>
      </template>
    </Popover>
  </span>
</template>
