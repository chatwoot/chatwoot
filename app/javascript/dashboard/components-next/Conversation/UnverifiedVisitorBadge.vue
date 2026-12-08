<script setup>
import { useBranding } from 'shared/composables/useBranding';
import Popover from 'dashboard/components-next/popover/Popover.vue';

defineProps({
  align: {
    type: String,
    default: 'start',
  },
});

const { replaceInstallationName } = useBranding();
</script>

<template>
  <span class="inline-flex flex-shrink-0" @click.stop>
    <Popover :align="align" open-on-hover>
      <template #default="{ isOpen }">
        <button
          type="button"
          class="inline-flex items-center flex-shrink-0 gap-1 h-5 px-1.5 rounded-md border border-n-amber-6 text-n-amber-11 text-label-small leading-none cursor-help"
          :class="isOpen ? 'bg-n-amber-4' : 'bg-n-amber-3'"
        >
          <span class="i-lucide-shield-alert size-3.5 flex-shrink-0" />
          {{ $t('CONVERSATION.UNVERIFIED_VISITOR.BADGE') }}
        </button>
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
            {{
              replaceInstallationName(
                $t('CONVERSATION.UNVERIFIED_VISITOR.DESCRIPTION')
              )
            }}
          </p>
          <p class="m-0 text-xs leading-5 text-n-slate-12">
            {{ $t('CONVERSATION.UNVERIFIED_VISITOR.ADVICE') }}
          </p>
        </div>
      </template>
    </Popover>
  </span>
</template>
