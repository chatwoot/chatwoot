<script setup>
import { computed, ref, watch } from 'vue';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';

import Button from 'dashboard/components-next/button/Button.vue';
import Editor from 'dashboard/components-next/Editor/Editor.vue';
import ContactNoteItem from 'dashboard/components-next/Contacts/ContactsSidebar/components/ContactNoteItem.vue';
import PanelSection from '../PanelSection.vue';
import CollapseTransition from '../CollapseTransition.vue';
import RowsSkeleton from '../RowsSkeleton.vue';
import { NOTES_PEEK_LIMIT } from '../constants';
import { useContactNotes } from '../useContactNotes';
import { useScrollBackOnFold } from '../useScrollBackOnFold';
import { useSidebarConversation } from '../useSidebarConversation';

const store = useStore();
const { contactId } = useSidebarConversation();
const { notes, writtenBy, togglePin } = useContactNotes();

const uiFlags = useMapGetter('contactNotes/getUIFlags');

const leadingNotes = computed(() => notes.value.slice(0, NOTES_PEEK_LIMIT));
const olderNotes = computed(() => notes.value.slice(NOTES_PEEK_LIMIT));

const showOlder = ref(false);
const leadingNotesRef = useScrollBackOnFold(showOlder);
const isComposing = ref(false);
const content = ref('');

const cancel = () => {
  isComposing.value = false;
  content.value = '';
};

const save = async () => {
  if (!isComposing.value || !content.value || uiFlags.value.isCreating) return;
  await store.dispatch('contactNotes/create', {
    content: content.value,
    contactId: contactId.value,
  });
  cancel();
};

const onDelete = noteId => {
  store.dispatch('contactNotes/delete', { noteId, contactId: contactId.value });
};

useKeyboardEvents({
  '$mod+Enter': { action: save, allowOnFocusedInput: true },
});

watch(contactId, () => {
  cancel();
  showOlder.value = false;
});
</script>

<template>
  <PanelSection
    :title="$t('CONVERSATION_SIDEBAR.PANEL.SECTIONS.NOTES')"
    :count="notes.length || null"
  >
    <template #action>
      <Button
        ghost
        xs
        icon="i-lucide-plus"
        :label="$t('CONVERSATION_SIDEBAR.PANEL.ADD_NOTE')"
        @click="isComposing = true"
      />
    </template>

    <div class="flex flex-col">
      <div
        v-if="isComposing"
        class="mt-1 mb-2 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak motion-safe:animate-fade-in-up"
      >
        <Editor
          v-model="content"
          focus-on-mount
          :placeholder="$t('CONTACTS_LAYOUT.SIDEBAR.NOTES.PLACEHOLDER')"
          :show-character-count="false"
          class="[&>div]:!border-transparent [&>div]:px-3 [&>div]:py-3"
        >
          <template #actions>
            <div class="flex items-center gap-2">
              <Button
                ghost
                slate
                sm
                :label="$t('DIALOG.BUTTONS.CANCEL')"
                @click="cancel"
              />
              <Button
                sm
                :label="$t('CONTACTS_LAYOUT.SIDEBAR.NOTES.SAVE')"
                :is-loading="uiFlags.isCreating"
                :disabled="!content || uiFlags.isCreating"
                @click="save"
              />
            </div>
          </template>
        </Editor>
      </div>

      <RowsSkeleton v-if="uiFlags.isFetching && !notes.length" />
      <p
        v-else-if="!notes.length && !isComposing"
        class="py-1 mb-0 text-sm text-n-slate-10"
      >
        {{ $t('CONTACTS_LAYOUT.SIDEBAR.NOTES.CONVERSATION_EMPTY_STATE') }}
      </p>
      <template v-else>
        <div ref="leadingNotesRef" class="scroll-mt-20">
          <ContactNoteItem
            v-for="(note, index) in leadingNotes"
            :key="note.id"
            class="py-2.5 !border-b-0 border-n-weak"
            :class="{ 'border-t': index > 0 }"
            :note="note"
            :written-by="writtenBy(note)"
            allow-delete
            allow-pin
            collapsible
            @delete="onDelete"
            @toggle-pin="togglePin"
          />
        </div>
        <CollapseTransition v-if="olderNotes.length" :is-open="showOlder">
          <ContactNoteItem
            v-for="note in olderNotes"
            :key="note.id"
            class="py-2.5 border-t border-n-weak !border-b-0"
            :note="note"
            :written-by="writtenBy(note)"
            allow-delete
            allow-pin
            collapsible
            @delete="onDelete"
            @toggle-pin="togglePin"
          />
        </CollapseTransition>
        <Button
          v-if="olderNotes.length"
          link
          slate
          xs
          :icon="showOlder ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          class="self-start mt-1"
          :label="
            showOlder
              ? $t('CONVERSATION_SIDEBAR.PANEL.SHOW_LESS')
              : $t('CONVERSATION_SIDEBAR.PANEL.OLDER_NOTES', olderNotes.length)
          "
          @click="showOlder = !showOlder"
        />
      </template>
    </div>
  </PanelSection>
</template>
