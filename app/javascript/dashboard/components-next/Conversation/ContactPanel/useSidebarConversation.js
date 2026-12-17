import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';

export function useSidebarConversation() {
  const currentChat = useMapGetter('getSelectedChat');
  const contactGetter = useMapGetter('contacts/getContact');

  const conversationId = computed(() => currentChat.value?.id);
  const contactId = computed(() => currentChat.value?.meta?.sender?.id);
  const contact = computed(() => contactGetter.value(contactId.value));

  return { currentChat, conversationId, contactId, contact };
}
