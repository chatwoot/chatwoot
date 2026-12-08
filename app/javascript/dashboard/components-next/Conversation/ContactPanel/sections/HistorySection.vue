<script setup>
import { computed, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useConversationRoutePath } from 'dashboard/composables/useConversationRoutePath';

import Button from 'dashboard/components-next/button/Button.vue';
import ContextMenu from 'dashboard/components/ui/ContextMenu.vue';
import ConversationContextMenu from 'dashboard/components/widgets/conversation/contextMenu/Index.vue';
import ViewAllConversations from 'dashboard/routes/dashboard/conversation/contact/ViewAllConversations.vue';
import PanelSection from '../PanelSection.vue';
import CollapseTransition from '../CollapseTransition.vue';
import RowsSkeleton from '../RowsSkeleton.vue';
import HistoryRow from './HistoryRow.vue';
import { HISTORY_PEEK_LIMIT } from '../constants';
import { useSidebarConversation } from '../useSidebarConversation';

const store = useStore();
const router = useRouter();
const { buildConversationPath } = useConversationRoutePath();
const { contactId, conversationId } = useSidebarConversation();

const conversationsGetter = useMapGetter(
  'contactConversations/getContactConversation'
);
const uiFlags = useMapGetter('contactConversations/getUIFlags');
const inboxGetter = useMapGetter('inboxes/getInbox');
const accountLabels = useMapGetter('labels/getLabels');

const conversations = computed(() =>
  conversationsGetter
    .value(contactId.value)
    .filter(conversation => conversation.id !== Number(conversationId.value))
);
const recentConversations = computed(() =>
  conversations.value.slice(0, HISTORY_PEEK_LIMIT)
);
const olderConversations = computed(() =>
  conversations.value.slice(HISTORY_PEEK_LIMIT)
);

const showOlder = ref(false);
const contextMenu = ref(null);

const open = (conversation, event) => {
  const path = buildConversationPath(conversation.id);
  if (!path) return;

  if (event.metaKey || event.ctrlKey) {
    window.open(
      `${window.chatwootConfig.hostURL}${path}`,
      '_blank',
      'noopener,noreferrer'
    );
    return;
  }
  router.push({ path });
};

const openContextMenu = (conversation, event) => {
  contextMenu.value = {
    conversation,
    x: event.pageX || event.clientX,
    y: event.pageY || event.clientY,
  };
};

watch(
  contactId,
  id => {
    showOlder.value = false;
    contextMenu.value = null;
    if (id) store.dispatch('contactConversations/get', id);
  },
  { immediate: true }
);
</script>

<template>
  <PanelSection
    :title="$t('CONVERSATION_SIDEBAR.PANEL.SECTIONS.PREVIOUS_CONVERSATIONS')"
    :count="conversations.length || null"
  >
    <template #action>
      <ViewAllConversations
        variant="ghost"
        size="xs"
        icon=""
        :label="$t('CONVERSATION_SIDEBAR.PANEL.VIEW_ALL')"
      />
    </template>
    <RowsSkeleton v-if="uiFlags.isFetching && !conversations.length" />
    <p
      v-else-if="!conversations.length"
      class="py-1 mb-0 text-sm text-n-slate-10"
    >
      {{ $t('CONTACT_PANEL.CONVERSATIONS.NO_RECORDS_FOUND') }}
    </p>
    <div v-else class="flex flex-col">
      <HistoryRow
        v-for="conversation in recentConversations"
        :key="conversation.id"
        :conversation="conversation"
        :inbox-name="inboxGetter(conversation.inbox_id)?.name"
        :account-labels="accountLabels"
        @open="open(conversation, $event)"
        @contextmenu.prevent="openContextMenu(conversation, $event)"
      />
      <template v-if="olderConversations.length">
        <CollapseTransition :is-open="showOlder">
          <HistoryRow
            v-for="conversation in olderConversations"
            :key="conversation.id"
            :conversation="conversation"
            :inbox-name="inboxGetter(conversation.inbox_id)?.name"
            :account-labels="accountLabels"
            @open="open(conversation, $event)"
            @contextmenu.prevent="openContextMenu(conversation, $event)"
          />
        </CollapseTransition>
        <Button
          link
          slate
          xs
          :icon="showOlder ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          class="self-start mt-1"
          :label="
            showOlder
              ? $t('CONVERSATION_SIDEBAR.PANEL.SHOW_LESS')
              : $t('CONVERSATION_SIDEBAR.PANEL.MORE_COUNT', {
                  count: olderConversations.length,
                })
          "
          @click="showOlder = !showOlder"
        />
      </template>
    </div>
    <ContextMenu
      v-if="contextMenu"
      :x="contextMenu.x"
      :y="contextMenu.y"
      @close="contextMenu = null"
    >
      <ConversationContextMenu
        :status="contextMenu.conversation.status"
        :inbox-id="contextMenu.conversation.inbox_id"
        :priority="contextMenu.conversation.priority"
        :chat-id="contextMenu.conversation.id"
        :has-unread-messages="contextMenu.conversation.unread_count > 0"
        :conversation-labels="contextMenu.conversation.labels"
        :conversation-url="buildConversationPath(contextMenu.conversation.id)"
        :allowed-options="['open-new-tab', 'copy-link']"
        @close="contextMenu = null"
      />
    </ContextMenu>
  </PanelSection>
</template>
