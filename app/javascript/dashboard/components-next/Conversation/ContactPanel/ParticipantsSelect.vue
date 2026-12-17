<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAgentsList } from 'dashboard/composables/useAgentsList';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import PropertySelect from './PropertySelect.vue';
import { PARTICIPANTS_STACK_LIMIT } from './constants';
import { useSidebarConversation } from './useSidebarConversation';

const store = useStore();
const { t } = useI18n();
const { conversationId } = useSidebarConversation();
const { agentsList } = useAgentsList(false);
const currentUser = useMapGetter('getCurrentUser');
const watchersGetter = useMapGetter('conversationWatchers/getByConversationId');

const watchers = computed(
  () => watchersGetter.value(conversationId.value) || []
);
const watcherIds = computed(() => watchers.value.map(watcher => watcher.id));
const isWatching = computed(() =>
  watcherIds.value.includes(currentUser.value.id)
);
const stack = computed(() => watchers.value.slice(0, PARTICIPANTS_STACK_LIMIT));
const overflowCount = computed(
  () => watchers.value.length - stack.value.length
);

const fetchWatchers = () => {
  store.dispatch('conversationWatchers/show', {
    conversationId: conversationId.value,
  });
};

watch(conversationId, fetchWatchers, { immediate: true });

const menuItems = computed(() => [
  ...(isWatching.value
    ? []
    : [
        {
          label: t('CONVERSATION_PARTICIPANTS.WATCH_CONVERSATION'),
          value: 'join',
          action: 'join',
          icon: 'i-lucide-user-round-plus',
        },
      ]),
  ...agentsList.value.map(agent => ({
    label: agent.name,
    value: agent.id,
    action: 'toggle',
    thumbnail: { name: agent.name, src: agent.thumbnail },
    isSelected: watcherIds.value.includes(agent.id),
  })),
]);

const updateWatchers = async userIds => {
  try {
    await store.dispatch('conversationWatchers/update', {
      conversationId: conversationId.value,
      userIds,
    });
    useAlert(t('CONVERSATION_PARTICIPANTS.API.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(
      error?.message || t('CONVERSATION_PARTICIPANTS.API.ERROR_MESSAGE')
    );
  }
  fetchWatchers();
};

const onSelect = ({ action, value }) => {
  if (action === 'join') {
    updateWatchers([...watcherIds.value, currentUser.value.id]);
    return;
  }
  updateWatchers(
    watcherIds.value.includes(value)
      ? watcherIds.value.filter(id => id !== value)
      : [...watcherIds.value, value]
  );
};
</script>

<template>
  <PropertySelect
    :title="$t('CONVERSATION_PARTICIPANTS.SIDEBAR_TITLE')"
    :label="overflowCount ? `+${overflowCount}` : ''"
    :menu-items="menuItems"
    show-search
    keep-open-on-select
    @select="onSelect"
  >
    <template v-if="stack.length" #leading>
      <span class="flex items-center">
        <Avatar
          v-for="(watcher, index) in stack"
          :key="watcher.id"
          :name="watcher.name"
          :src="watcher.thumbnail"
          :size="20"
          rounded-full
          class="rounded-full ring-2 ring-n-surface-2"
          :class="{ '-ms-1.5': index > 0 }"
        />
      </span>
    </template>
  </PropertySelect>
</template>
