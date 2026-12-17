<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useTimeoutFn } from '@vueuse/core';
import { useAlert, useTrack } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAgentsList } from 'dashboard/composables/useAgentsList';
import { useConversationLabels } from 'dashboard/composables/useConversationLabels';
import { useConversationSuggestions } from 'dashboard/composables/useConversationSuggestions';
import { CONVERSATION_PRIORITY } from 'shared/constants/messages';
import {
  CAPTAIN_EVENTS,
  CONVERSATION_EVENTS,
} from 'dashboard/helper/AnalyticsHelper/events';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import SuggestButton from 'dashboard/components-next/captain/classifier/SuggestButton.vue';
import SuggestionSkeleton from 'dashboard/components-next/captain/classifier/SuggestionSkeleton.vue';
import EmojiIcon from 'dashboard/components-next/emoji-icon-picker/EmojiIcon.vue';
import PropertyRow from './PropertyRow.vue';
import PropertySelect from './PropertySelect.vue';
import ParticipantsSelect from './ParticipantsSelect.vue';
import PrioritySuggestion from './PrioritySuggestion.vue';
import ConversationLabels from './ConversationLabels.vue';
import MacrosMenu from './MacrosMenu.vue';

const EMPTY_NOTE_DURATION = 2500;

const store = useStore();
const { t } = useI18n();

const currentChat = useMapGetter('getSelectedChat');
const currentUser = useMapGetter('getCurrentUser');
const teams = useMapGetter('teams/getTeams');
const { agentsList } = useAgentsList(true, { includeAIAssignees: true });
const { accountLabels, savedLabels, onUpdateLabels } = useConversationLabels();

const {
  isEnabled: isSuggestionsEnabled,
  isActive: isPrioritySuggestionActive,
  isLoading: isSuggestingPriority,
  suggestions: prioritySuggestion,
  toggleSuggestions: togglePrioritySuggestion,
  dismiss: dismissPrioritySuggestion,
} = useConversationSuggestions('priority', currentChat);

const {
  isActive: isLabelSuggestionActive,
  isLoading: isSuggestingLabels,
  suggestions: labelSuggestion,
  toggleSuggestions: toggleLabelSuggestions,
  dismiss: dismissLabelSuggestions,
} = useConversationSuggestions('labels', currentChat);

const conversationId = computed(() => currentChat.value.id);

const assignee = computed(() => currentChat.value.meta.assignee);
const assigneeType = computed(
  () => currentChat.value.meta.assignee_type || 'User'
);

const isCurrentAssignee = agent =>
  assignee.value?.id === agent.id &&
  assigneeType.value === (agent.assignee_type || 'User');

const assignAgent = agent => {
  const type = agent ? agent.assignee_type || 'User' : null;
  store.dispatch('setCurrentChatAssignee', {
    conversationId: conversationId.value,
    assignee: agent,
    assigneeType: type,
  });
  store
    .dispatch('assignAgent', {
      conversationId: conversationId.value,
      agentId: agent?.id ?? null,
      assigneeType: type,
    })
    .then(() => useAlert(t('CONVERSATION.CHANGE_AGENT')));
};

const agentMenuItems = computed(() =>
  agentsList.value.map(agent => ({
    label: agent.name,
    value: `${agent.assignee_type || 'User'}-${agent.id}`,
    action: 'assign',
    agent,
    icon: agent.id === 0 ? 'i-lucide-circle-slash' : '',
    isSelected: agent.id !== 0 && isCurrentAssignee(agent),
  }))
);

const onSelectAgent = ({ agent }) => {
  assignAgent(agent.id === 0 || isCurrentAssignee(agent) ? null : agent);
};

const showSelfAssign = computed(
  () =>
    !assignee.value ||
    assignee.value.id !== currentUser.value.id ||
    assigneeType.value !== 'User'
);

const assignToMe = () => {
  const {
    account_id,
    availability_status,
    available_name,
    email,
    id,
    name,
    role,
    avatar_url,
  } = currentUser.value;
  assignAgent({
    account_id,
    availability_status,
    available_name,
    email,
    id,
    name,
    role,
    thumbnail: avatar_url,
  });
};

const team = computed(() => currentChat.value.meta.team);

const teamMenuItems = computed(() => [
  ...(team.value
    ? [
        {
          label: t('TEAMS_SETTINGS.LIST.NONE'),
          value: 0,
          action: 'team',
          icon: 'i-lucide-circle-slash',
        },
      ]
    : []),
  ...teams.value.map(item => ({
    label: item.name,
    value: item.id,
    action: 'team',
    emoji: item.icon,
    iconColor: item.icon_color,
    isSelected: item.id === team.value?.id,
  })),
]);

const onSelectTeam = ({ value }) => {
  const selected = teams.value.find(item => item.id === value) || null;
  const nextTeam = selected && selected.id !== team.value?.id ? selected : null;
  store.dispatch('setCurrentChatTeam', {
    team: nextTeam,
    conversationId: conversationId.value,
  });
  store
    .dispatch('assignTeam', {
      conversationId: conversationId.value,
      teamId: nextTeam ? nextTeam.id : 0,
    })
    .then(() => useAlert(t('CONVERSATION.CHANGE_TEAM')));
};

const priorityOptions = computed(() => [
  {
    id: null,
    name: t('CONVERSATION.PRIORITY.OPTIONS.NONE'),
    icon: 'i-woot-priority-empty',
  },
  {
    id: CONVERSATION_PRIORITY.URGENT,
    name: t('CONVERSATION.PRIORITY.OPTIONS.URGENT'),
    icon: 'i-woot-priority-urgent',
  },
  {
    id: CONVERSATION_PRIORITY.HIGH,
    name: t('CONVERSATION.PRIORITY.OPTIONS.HIGH'),
    icon: 'i-woot-priority-high',
  },
  {
    id: CONVERSATION_PRIORITY.MEDIUM,
    name: t('CONVERSATION.PRIORITY.OPTIONS.MEDIUM'),
    icon: 'i-woot-priority-medium',
  },
  {
    id: CONVERSATION_PRIORITY.LOW,
    name: t('CONVERSATION.PRIORITY.OPTIONS.LOW'),
    icon: 'i-woot-priority-low',
  },
]);

const currentPriority = computed(() =>
  priorityOptions.value.find(option => option.id === currentChat.value.priority)
);

const priorityMenuItems = computed(() =>
  priorityOptions.value.map(option => ({
    label: option.name,
    value: option.id,
    action: 'priority',
    icon: option.icon,
    isSelected: !!option.id && option.id === currentChat.value.priority,
  }))
);

const assignPriority = option => {
  const oldValue = currentChat.value.priority;
  const priority = option.id;
  store.dispatch('setCurrentChatPriority', {
    priority,
    conversationId: conversationId.value,
  });
  store
    .dispatch('assignPriority', {
      conversationId: conversationId.value,
      priority,
    })
    .then(() => {
      useTrack(CONVERSATION_EVENTS.CHANGE_PRIORITY, {
        oldValue,
        newValue: priority,
        from: 'Conversation Sidebar',
      });
      useAlert(
        t('CONVERSATION.PRIORITY.CHANGE_PRIORITY.SUCCESSFUL', {
          priority: option.name,
          conversationId: conversationId.value,
        })
      );
    });
};

const onSelectPriority = ({ value }) => {
  const option = priorityOptions.value.find(item => item.id === value);
  const isSame = value && value === currentChat.value.priority;
  assignPriority(isSame ? priorityOptions.value[0] : option);
};

const suggestedPriority = computed(() => {
  const priority = prioritySuggestion.value?.priority;
  if (priority === currentChat.value.priority) return undefined;
  return priorityOptions.value.find(option => option.id === priority);
});

const showEmptyPriorityNote = computed(
  () =>
    isPrioritySuggestionActive.value &&
    !isSuggestingPriority.value &&
    !suggestedPriority.value
);

const isPriorityBeingReplaced = computed(
  () =>
    isPrioritySuggestionActive.value &&
    !isSuggestingPriority.value &&
    !!suggestedPriority.value &&
    !!currentPriority.value?.id
);

const acceptSuggestedPriority = () => {
  assignPriority(suggestedPriority.value);
  dismissPrioritySuggestion();
};

const rejectedLabels = ref([]);

const suggestedLabels = computed(() => {
  const titles = (labelSuggestion.value?.labels || []).map(
    ({ title }) => title
  );
  return accountLabels.value.filter(
    ({ title }) =>
      titles.includes(title) &&
      !savedLabels.value.includes(title) &&
      !rejectedLabels.value.includes(title)
  );
});

const { start: hideEmptyNote, stop: cancelHideEmptyNote } = useTimeoutFn(
  dismissLabelSuggestions,
  EMPTY_NOTE_DURATION,
  { immediate: false }
);

watch(
  () => [
    isLabelSuggestionActive.value,
    isSuggestingLabels.value,
    suggestedLabels.value.length,
  ],
  ([isActive, isLoading, remaining], [, , previous]) => {
    cancelHideEmptyNote();
    if (!isActive || isLoading || remaining) return;

    if (previous) dismissLabelSuggestions();
    else hideEmptyNote();
  }
);

const suggestPriority = () => {
  if (!isPrioritySuggestionActive.value) {
    useTrack(CAPTAIN_EVENTS.PRIORITY_SUGGESTION_REQUESTED, {
      conversationId: conversationId.value,
    });
  }
  togglePrioritySuggestion();
};

const suggestLabels = () => {
  if (!isLabelSuggestionActive.value) {
    useTrack(CAPTAIN_EVENTS.LABEL_SUGGESTIONS_REQUESTED, {
      conversationId: conversationId.value,
    });
  }
  rejectedLabels.value = [];
  toggleLabelSuggestions();
};

const acceptSuggestedLabels = async labels => {
  const titles = labels.map(({ title }) => title);
  await onUpdateLabels([...savedLabels.value, ...titles]);
  if (titles.every(title => savedLabels.value.includes(title))) return;

  useAlert(t('CONVERSATION.SUGGESTIONS.APPLY_ERROR'));
  if (!isLabelSuggestionActive.value) toggleLabelSuggestions();
};

const rejectSuggestedLabel = ({ title }) => {
  rejectedLabels.value.push(title);
};
</script>

<template>
  <section class="flex flex-col px-4 py-2 border-t border-n-weak">
    <PropertyRow :label="$t('CONVERSATION_SIDEBAR.PANEL.PROPERTIES.ASSIGNEE')">
      <PropertySelect
        :title="$t('CONVERSATION_SIDEBAR.ASSIGNEE_LABEL')"
        :label="assignee?.name"
        :menu-items="agentMenuItems"
        show-search
        @select="onSelectAgent"
      >
        <template v-if="assignee" #leading>
          <Avatar
            :name="assignee.name"
            :src="assignee.thumbnail"
            :status="assignee.availability_status"
            :size="20"
            rounded-full
            hide-offline-status
          />
        </template>
        <template #thumbnail="{ item }">
          <Avatar
            v-if="item.agent.id !== 0"
            :name="item.agent.name"
            :src="item.agent.thumbnail"
            :status="item.agent.availability_status"
            :size="20"
            rounded-full
            hide-offline-status
          />
        </template>
      </PropertySelect>
      <Button
        v-if="showSelfAssign && !assignee"
        link
        xs
        class="flex-shrink-0 ms-auto"
        :label="$t('CONVERSATION_SIDEBAR.SELF_ASSIGN')"
        @click="assignToMe"
      />
      <Button
        v-else-if="showSelfAssign"
        v-tooltip.top="$t('CONVERSATION_SIDEBAR.SELF_ASSIGN')"
        ghost
        slate
        xs
        icon="i-lucide-user-round-check"
        class="flex-shrink-0 ms-auto"
        @click="assignToMe"
      />
    </PropertyRow>

    <PropertyRow :label="$t('CONVERSATION_SIDEBAR.PANEL.PROPERTIES.TEAM')">
      <PropertySelect
        :title="$t('CONVERSATION_SIDEBAR.TEAM_LABEL')"
        :label="team?.name"
        :menu-items="teamMenuItems"
        show-search
        @select="onSelectTeam"
      >
        <template v-if="team?.icon" #leading>
          <EmojiIcon
            :value="team.icon"
            :color="team.icon_color"
            class="flex-shrink-0 size-4"
          />
        </template>
      </PropertySelect>
    </PropertyRow>

    <PropertyRow
      :label="$t('CONVERSATION_SIDEBAR.PANEL.PROPERTIES.PRIORITY')"
      align-top
    >
      <div class="flex flex-wrap items-center flex-1 min-w-0 min-h-8">
        <PropertySelect
          :title="$t('CONVERSATION.PRIORITY.TITLE')"
          :label="currentPriority?.id ? currentPriority.name : ''"
          :icon="currentPriority?.id ? currentPriority.icon : ''"
          :menu-items="priorityMenuItems"
          :strikethrough="isPriorityBeingReplaced"
          @select="onSelectPriority"
        />
        <SuggestionSkeleton
          v-if="isSuggestingPriority"
          class="w-16 h-6 rounded animate-pop-in"
        />
        <PrioritySuggestion
          v-else-if="isPrioritySuggestionActive && suggestedPriority"
          :suggested="suggestedPriority"
          @accept="acceptSuggestedPriority"
          @reject="dismissPrioritySuggestion"
        />
        <span
          v-else-if="showEmptyPriorityNote"
          class="inline-flex items-center h-6 min-w-0 gap-1 text-xs text-n-slate-11 animate-fade-in-up"
        >
          <Icon
            icon="i-ph-sparkle-fill"
            class="flex-shrink-0 size-3 text-n-iris-9"
          />
          <span class="truncate">
            {{ $t('CONVERSATION.SUGGESTIONS.EMPTY') }}
          </span>
        </span>
      </div>
      <SuggestButton
        v-if="isSuggestionsEnabled"
        class="mt-1.5"
        :is-active="isPrioritySuggestionActive"
        :is-loading="isSuggestingPriority"
        @click="suggestPriority"
      />
    </PropertyRow>

    <PropertyRow
      :label="$t('CONVERSATION_SIDEBAR.PANEL.PROPERTIES.LABELS')"
      align-top
    >
      <ConversationLabels
        class="flex-1 min-w-0 py-1"
        :suggested-labels="suggestedLabels"
        :is-suggestion-active="isLabelSuggestionActive"
        :is-suggesting="isSuggestingLabels"
        @accept-suggestion="acceptSuggestedLabels([$event])"
        @reject-suggestion="rejectSuggestedLabel"
        @accept-all-suggestions="acceptSuggestedLabels(suggestedLabels)"
      />
      <SuggestButton
        v-if="isSuggestionsEnabled"
        class="mt-1.5"
        :is-active="isLabelSuggestionActive"
        :is-loading="isSuggestingLabels"
        @click="suggestLabels"
      />
    </PropertyRow>

    <PropertyRow
      :label="$t('CONVERSATION_SIDEBAR.PANEL.PROPERTIES.PARTICIPANTS')"
    >
      <ParticipantsSelect />
    </PropertyRow>

    <woot-feature-toggle feature-key="macros">
      <PropertyRow :label="$t('CONVERSATION_SIDEBAR.PANEL.PROPERTIES.MACROS')">
        <MacrosMenu />
      </PropertyRow>
    </woot-feature-toggle>
  </section>
</template>
