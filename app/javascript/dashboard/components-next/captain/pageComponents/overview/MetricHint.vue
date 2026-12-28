<script setup>
import Popover from 'dashboard/components-next/popover/Popover.vue';

defineProps({
  label: { type: String, required: true },
  description: { type: String, required: true },
  note: { type: String, default: '' },
});

// Hover shows the description and the note label. The note opens once the pointer rests
// on the card, or when the user pins the card with a click, tap or keyboard.
const isNoteOpen = ({ isPinned, hasPointerRested }) =>
  isPinned || hasPointerRested;
</script>

<template>
  <span class="inline-flex" @click.stop>
    <Popover align="start" open-on-hover lock-placement>
      <template #default="{ isOpen }">
        <button
          type="button"
          class="inline-flex p-0 transition-colors bg-transparent border-0 cursor-help"
          :class="
            isOpen ? 'text-n-slate-12' : 'text-n-slate-8 hover:text-n-slate-12'
          "
          :aria-label="label"
          :aria-expanded="isOpen"
        >
          <span class="i-lucide-info size-3.5" />
        </button>
      </template>
      <template #content="state">
        <div class="flex flex-col w-72 pb-4 text-start" @click="state.pin">
          <p class="m-0 px-4 pt-4 text-xs leading-5 text-n-slate-11">
            {{ description }}
          </p>
          <template v-if="note">
            <div
              class="flex items-center gap-1 px-4 pt-3 text-xs leading-5 font-medium text-n-slate-12"
              :class="{ 'cursor-pointer': !isNoteOpen(state) }"
            >
              <span>{{ $t('CAPTAIN.OVERVIEW.HINT_DETAILS_LABEL') }}</span>
              <span
                class="i-lucide-chevron-down size-3.5 flex-shrink-0 text-n-slate-9 transition-transform duration-[220ms] ease-[cubic-bezier(0.23,1,0.32,1)] motion-reduce:transition-none"
                :class="
                  isNoteOpen(state) ? 'rotate-0' : '-rotate-90 rtl:rotate-90'
                "
              />
            </div>
            <div
              class="grid transition-[grid-template-rows] duration-[220ms] ease-[cubic-bezier(0.23,1,0.32,1)] motion-reduce:transition-none"
              :class="isNoteOpen(state) ? 'grid-rows-[1fr]' : 'grid-rows-[0fr]'"
            >
              <!-- Vue renders inert="false" for false, which browsers treat as inert, so pass null. -->
              <div
                data-metric-note
                class="min-h-0 overflow-hidden"
                :inert="isNoteOpen(state) ? null : true"
              >
                <p
                  class="m-0 px-4 pt-1 text-xs leading-5 text-n-slate-11 transition-[opacity,transform] duration-[180ms] ease-[cubic-bezier(0.23,1,0.32,1)] motion-reduce:transition-none motion-reduce:translate-y-0"
                  :class="
                    isNoteOpen(state)
                      ? 'opacity-100 translate-y-0 delay-[40ms]'
                      : 'opacity-0 -translate-y-1'
                  "
                >
                  {{ note }}
                </p>
              </div>
            </div>
          </template>
        </div>
      </template>
    </Popover>
  </span>
</template>
