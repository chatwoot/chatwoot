<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useEmitter } from 'dashboard/composables/emitter';
import {
  CMD_SWITCH_SORT,
  CMD_SWITCH_STATUS,
} from 'dashboard/helper/commandbar/events';
import { useMapGetter, useStore } from 'dashboard/composables/store.js';
import wootConstants from 'dashboard/constants/globals';
import SelectMenu from 'dashboard/components-next/selectmenu/SelectMenu.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  DropdownBody,
  DropdownContainer,
  DropdownItem,
  DropdownSection,
  DropdownSeparator,
} from 'dashboard/components-next/dropdown-menu/base';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';

defineProps({
  showStatusFilter: {
    type: Boolean,
    default: true,
  },
});

const emit = defineEmits(['changeFilter']);

const store = useStore();
const { t } = useI18n();
const { SORT_BY_TYPE } = wootConstants;

provideDropdownTeleport();

const { updateUISettings } = useUISettings();

const chatStatusFilter = useMapGetter('getChatStatusFilter');
const chatSortFilter = useMapGetter('getChatSortFilter');

const currentStatusFilter = computed(() => {
  return chatStatusFilter.value || wootConstants.STATUS_TYPE.OPEN;
});

const currentSortBy = computed(() => {
  return chatSortFilter.value || SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC;
});

const chatStatusOptions = computed(() => [
  {
    label: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.open.TEXT'),
    value: 'open',
  },
  {
    label: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.resolved.TEXT'),
    value: 'resolved',
  },
  {
    label: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.pending.TEXT'),
    value: 'pending',
  },
  {
    label: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.snoozed.TEXT'),
    value: 'snoozed',
  },
  {
    label: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.all.TEXT'),
    value: 'all',
  },
]);

const sortOptions = useMapGetter('getConversationSortOptions');
const chatSortSections = computed(() => {
  const mostRecent = t('CHAT_LIST.SORT_MENU.ORDERS.MOST_RECENT');
  const leastRecent = t('CHAT_LIST.SORT_MENU.ORDERS.LEAST_RECENT');

  return [
    {
      title: t('CHAT_LIST.SORT_MENU.GROUPS.LAST_ACTIVITY'),
      options: [
        { label: mostRecent, value: SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC },
        { label: leastRecent, value: SORT_BY_TYPE.LAST_ACTIVITY_AT_ASC },
      ],
    },
    {
      title: t('CHAT_LIST.SORT_MENU.GROUPS.LAST_MESSAGE'),
      options: [
        { label: mostRecent, value: SORT_BY_TYPE.LAST_MESSAGE_AT_DESC },
        { label: leastRecent, value: SORT_BY_TYPE.LAST_MESSAGE_AT_ASC },
      ],
    },
    {
      title: t('CHAT_LIST.SORT_MENU.GROUPS.DATE_CREATED'),
      options: [
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.NEWEST_CONVERSATION'),
          value: SORT_BY_TYPE.CREATED_AT_DESC,
        },
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.OLDEST_CONVERSATION'),
          value: SORT_BY_TYPE.CREATED_AT_ASC,
        },
      ],
    },
    {
      title: t('CHAT_LIST.SORT_MENU.GROUPS.PRIORITY'),
      options: [
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.HIGHEST_PRIORITY'),
          value: SORT_BY_TYPE.PRIORITY_DESC,
        },
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.LOWEST_PRIORITY'),
          value: SORT_BY_TYPE.PRIORITY_ASC,
        },
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.PRIORITY_THEN_AGE'),
          value: SORT_BY_TYPE.PRIORITY_DESC_CREATED_AT_ASC,
        },
      ],
    },
    {
      title: t('CHAT_LIST.SORT_MENU.GROUPS.UNREAD_COUNT'),
      options: [
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.HIGHEST_UNREAD'),
          value: SORT_BY_TYPE.UNREAD,
        },
      ],
    },
    {
      title: t('CHAT_LIST.SORT_MENU.GROUPS.PENDING_RESPONSE'),
      options: [
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.LONGEST_WAITING'),
          value: SORT_BY_TYPE.WAITING_SINCE_ASC,
        },
        {
          label: t('CHAT_LIST.SORT_MENU.ORDERS.SHORTEST_WAITING'),
          value: SORT_BY_TYPE.WAITING_SINCE_DESC,
        },
      ],
    },
  ]
    .map(({ title, options }) => ({
      title,
      options: options.filter(option =>
        sortOptions.value.includes(option.value)
      ),
    }))
    .filter(section => section.options.length);
});

const activeChatStatusLabel = computed(
  () =>
    chatStatusOptions.value.find(m => m.value === chatStatusFilter.value)
      ?.label || ''
);

const saveSelectedFilter = (type, value) => {
  updateUISettings({
    conversations_filter_by: {
      status: type === 'status' ? value : currentStatusFilter.value,
      order_by: type === 'sort' ? value : currentSortBy.value,
    },
  });
};

const handleStatusChange = value => {
  emit('changeFilter', value, 'status');
  store.dispatch('setChatStatusFilter', value);
  saveSelectedFilter('status', value);
};

const handleSortChange = value => {
  emit('changeFilter', value, 'sort');
  store.dispatch('setChatSortFilter', value);
  saveSelectedFilter('sort', value);
};

useEmitter(CMD_SWITCH_STATUS, handleStatusChange);
useEmitter(CMD_SWITCH_SORT, handleSortChange);
</script>

<template>
  <DropdownContainer class="shrink-0">
    <template #trigger="{ isOpen, toggle }">
      <NextButton
        v-tooltip.right="t('CHAT_LIST.SORT_TOOLTIP_LABEL')"
        :aria-label="t('CHAT_LIST.SORT_TOOLTIP_LABEL')"
        :aria-expanded="isOpen"
        icon="i-lucide-arrow-up-down"
        slate
        faded
        xs
        @click="toggle"
      />
    </template>
    <DropdownBody class="w-72 max-w-[calc(100vw-2rem)]">
      <li
        v-if="showStatusFilter"
        class="relative z-10 flex items-center justify-between gap-2 px-2"
      >
        <span class="text-sm truncate text-n-slate-12">
          {{ $t('CHAT_LIST.CHAT_SORT.STATUS') }}
        </span>
        <SelectMenu
          :model-value="currentStatusFilter"
          :options="chatStatusOptions"
          :label="activeChatStatusLabel"
          sub-menu-position="bottom"
          @update:model-value="handleStatusChange"
        />
      </li>
      <template
        v-for="(section, index) in chatSortSections"
        :key="section.title"
      >
        <li v-if="index || showStatusFilter" role="presentation">
          <DropdownSeparator />
        </li>
        <li>
          <DropdownSection
            :title="section.title"
            class="[&>div]:mb-1 [&>div]:uppercase [&>ul]:gap-0"
          >
            <DropdownItem
              v-for="option in section.options"
              :key="option.value"
              :click="() => handleSortChange(option.value)"
              :aria-label="`${section.title} · ${option.label}`"
              :aria-pressed="currentSortBy === option.value"
              class="justify-between gap-2 rounded-lg hover:bg-n-alpha-2"
              :class="{ 'bg-n-alpha-2': currentSortBy === option.value }"
            >
              <span>{{ option.label }}</span>
              <span
                v-if="currentSortBy === option.value"
                aria-hidden="true"
                class="i-lucide-check size-4 shrink-0 text-n-blue-11"
              />
            </DropdownItem>
          </DropdownSection>
        </li>
      </template>
    </DropdownBody>
  </DropdownContainer>
</template>
