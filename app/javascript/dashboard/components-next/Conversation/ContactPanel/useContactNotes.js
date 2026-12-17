import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { MAX_PINNED_NOTES } from './constants';
import { useSidebarConversation } from './useSidebarConversation';

export const useContactNotes = () => {
  const store = useStore();
  const { t } = useI18n();
  const { contactId } = useSidebarConversation();
  const currentUser = useMapGetter('getCurrentUser');
  const notesGetter = useMapGetter('contactNotes/getAllNotesByContactId');

  const notes = computed(() => notesGetter.value(contactId.value));
  const pinnedNotes = computed(() => notes.value.filter(note => note.pinned));

  const writtenBy = note =>
    note.user?.id === currentUser.value.id
      ? t('CONTACTS_LAYOUT.SIDEBAR.NOTES.YOU')
      : note.user?.name || t('CONVERSATION.BOT');

  const togglePin = async note => {
    if (!note.pinned && pinnedNotes.value.length >= MAX_PINNED_NOTES) {
      useAlert(
        t('CONTACTS_LAYOUT.SIDEBAR.NOTES.PIN_LIMIT', {
          count: MAX_PINNED_NOTES,
        })
      );
      return;
    }
    try {
      await store.dispatch('contactNotes/update', {
        contactId: contactId.value,
        noteId: note.id,
        pinned: !note.pinned,
      });
    } catch (error) {
      useAlert(
        error?.response?.data?.message ||
          t('CONTACTS_LAYOUT.SIDEBAR.NOTES.PIN_ERROR')
      );
    }
  };

  return { notes, pinnedNotes, writtenBy, togglePin };
};
