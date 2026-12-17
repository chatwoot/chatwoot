<script setup>
import { ref } from 'vue';
import { dynamicTime } from 'shared/helpers/timeHelper';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';

import Button from 'dashboard/components-next/button/Button.vue';
import CollapseTransition from './CollapseTransition.vue';
import { useContactNotes } from './useContactNotes';

const { pinnedNotes, writtenBy, togglePin } = useContactNotes();
const { formatMessage } = useMessageFormatter();

const expandedNoteId = ref(null);

const toggleExpanded = noteId => {
  expandedNoteId.value = expandedNoteId.value === noteId ? null : noteId;
};
</script>

<template>
  <div class="px-4">
    <CollapseTransition :is-open="!!pinnedNotes.length">
      <div class="pb-3.5">
        <ul
          class="flex flex-col m-0 list-none divide-y rounded-xl divide-n-weak bg-n-alpha-2"
        >
          <li
            v-for="note in pinnedNotes"
            :key="note.id"
            class="flex items-start gap-1 py-2 ps-1.5 pe-3"
          >
            <Button
              v-tooltip.top="$t('CONTACTS_LAYOUT.SIDEBAR.NOTES.UNPIN')"
              ghost
              slate
              xs
              icon="i-lucide-pin"
              class="flex-shrink-0 -my-0.5"
              @click="togglePin(note)"
            />
            <div
              class="flex-1 min-w-0 cursor-pointer"
              @click="toggleExpanded(note.id)"
            >
              <div
                v-dompurify-html="formatMessage(note.content)"
                class="prose-sm prose-p:text-sm prose-p:leading-5 prose-p:my-0 prose-ul:my-0 break-words text-n-slate-12"
                :class="{ 'line-clamp-2': expandedNoteId !== note.id }"
              />
              <p
                v-if="expandedNoteId === note.id"
                class="mt-1 mb-0 text-xs text-n-slate-11"
              >
                {{ writtenBy(note) }}
                {{ $t('CONTACTS_LAYOUT.SIDEBAR.NOTES.WROTE') }}
                {{ dynamicTime(note.createdAt) }}
              </p>
            </div>
          </li>
        </ul>
      </div>
    </CollapseTransition>
  </div>
</template>
