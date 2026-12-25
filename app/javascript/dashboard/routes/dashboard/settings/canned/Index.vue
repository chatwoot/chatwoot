<script setup>
import { useAlert } from 'dashboard/composables';
import CannedResponseDialog from './CannedResponseDialog.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStoreGetters, useStore } from 'dashboard/composables/store';
import { picoSearch } from '@chatwoot/pico-search';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import { isolateNumbers } from 'shared/helpers/bidiNumbers';
import { getTextDirection } from 'shared/helpers/textDirection';
import { VISIBILITY } from 'dashboard/helper/cannedResponseHelper';
import {
  usePageCommands,
  recordCommands,
} from 'dashboard/modules/command-bar/composables/usePageCommands';

import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import {
  BaseTable,
  BaseTableRow,
  BaseTableCell,
} from 'dashboard/components-next/table';

defineOptions({
  name: 'CannedResponseSettings',
});

const getters = useStoreGetters();
const store = useStore();
const { t } = useI18n();

const { getPlainText } = useMessageFormatter();

const showAddPopup = ref(false);
const loading = ref({});
const showEditPopup = ref(false);
const showDeleteConfirmationPopup = ref(false);
const activeResponse = ref({});
const cannedResponseAPI = ref({ message: '' });

const ALL_TAB = 'all';

const sortOrder = ref('asc');
const searchQuery = ref('');
const activeTab = ref(VISIBILITY.PERSONAL);

const records = computed(() =>
  getters.getSortedCannedResponses.value(sortOrder.value)
);

const tabs = computed(() => {
  const personal = records.value.filter(
    record => record.visibility === VISIBILITY.PERSONAL
  );
  const shared = records.value.filter(
    record => record.visibility !== VISIBILITY.PERSONAL
  );

  return [
    {
      key: VISIBILITY.PERSONAL,
      label: t('CANNED_MGMT.TABS.PERSONAL'),
      count: personal.length,
      records: personal,
    },
    {
      key: VISIBILITY.SHARED,
      label: t('CANNED_MGMT.TABS.SHARED'),
      count: shared.length,
      records: shared,
    },
    {
      key: ALL_TAB,
      label: t('CANNED_MGMT.TABS.ALL'),
      count: records.value.length,
      records: records.value,
    },
  ];
});

const activeTabIndex = computed(() =>
  tabs.value.findIndex(tab => tab.key === activeTab.value)
);

const tabRecords = computed(() => tabs.value[activeTabIndex.value].records);

const filteredRecords = computed(() => {
  const query = searchQuery.value.trim();
  if (!query) return tabRecords.value;
  return picoSearch(tabRecords.value, query, [
    { name: 'short_code', weight: 4 },
    'content',
  ]);
});

const noDataMessage = computed(() => {
  if (tabRecords.value.length) {
    return searchQuery.value ? t('CANNED_MGMT.NO_RESULTS') : '';
  }
  return activeTab.value === VISIBILITY.PERSONAL
    ? t('CANNED_MGMT.LIST.NO_PERSONAL')
    : t('CANNED_MGMT.LIST.NO_SHARED');
});

const newResponse = computed(() => ({
  visibility:
    activeTab.value === VISIBILITY.SHARED
      ? VISIBILITY.SHARED
      : VISIBILITY.PERSONAL,
}));
const uiFlags = computed(() => getters.getUIFlags.value);

const deleteConfirmText = computed(
  () =>
    `${t('CANNED_MGMT.DELETE.CONFIRM.YES')} ${activeResponse.value.short_code}`
);

const deleteRejectText = computed(
  () =>
    `${t('CANNED_MGMT.DELETE.CONFIRM.NO')} ${activeResponse.value.short_code}`
);

const deleteMessage = computed(() => {
  return ` ${activeResponse.value.short_code} ? `;
});

const toggleSort = () => {
  sortOrder.value = sortOrder.value === 'asc' ? 'desc' : 'asc';
};

const fetchCannedResponses = async () => {
  try {
    await store.dispatch('getCannedResponse');
  } catch (error) {
    // Ignore Error
  }
};

onMounted(() => {
  fetchCannedResponses();
});

const showAlertMessage = message => {
  loading[activeResponse.value.id] = false;
  activeResponse.value = {};
  cannedResponseAPI.value.message = message;
  useAlert(message);
};

const openAddPopup = () => {
  showAddPopup.value = true;
};
const hideAddPopup = () => {
  showAddPopup.value = false;
};

const openEditPopup = response => {
  showEditPopup.value = true;
  activeResponse.value = response;
};
const hideEditPopup = () => {
  showEditPopup.value = false;
};

const openDeletePopup = response => {
  showDeleteConfirmationPopup.value = true;
  activeResponse.value = response;
};

const closeDeletePopup = () => {
  showDeleteConfirmationPopup.value = false;
};

const deleteCannedResponse = async id => {
  try {
    await store.dispatch('deleteCannedResponse', id);
    showAlertMessage(t('CANNED_MGMT.DELETE.API.SUCCESS_MESSAGE'));
  } catch (error) {
    const errorMessage =
      error?.message || t('CANNED_MGMT.DELETE.API.ERROR_MESSAGE');
    showAlertMessage(errorMessage);
  }
};

const confirmDeletion = () => {
  loading[activeResponse.value.id] = true;
  closeDeletePopup();
  deleteCannedResponse(activeResponse.value.id);
};

const tableHeaders = computed(() => {
  return [
    t('CANNED_MGMT.LIST.TABLE_HEADER.SHORT_CODE'),
    t('CANNED_MGMT.LIST.TABLE_HEADER.ACTIONS'),
  ];
});

usePageCommands(() => [
  {
    id: 'add_canned_response',
    title: t('CANNED_MGMT.HEADER_BTN_TXT'),
    run: openAddPopup,
  },
  ...recordCommands({
    id: 'edit_canned_response',
    title: t('CANNED_MGMT.EDIT.TITLE'),
    icon: 'i-lucide-pencil',
    records: records.value,
    label: response => `/${response.short_code}`,
    run: openEditPopup,
  }),
  ...recordCommands({
    id: 'delete_canned_response',
    title: t('COMMAND_BAR.COMMANDS.DELETE_CANNED_RESPONSE'),
    icon: 'i-lucide-trash-2',
    records: records.value,
    label: response => `/${response.short_code}`,
    run: openDeletePopup,
  }),
]);
</script>

<template>
  <SettingsLayout
    :is-loading="uiFlags.fetchingList"
    :loading-message="$t('CANNED_MGMT.LOADING')"
    :no-records-found="!records.length"
    :no-records-message="$t('CANNED_MGMT.LIST.404')"
  >
    <template #header>
      <BaseSettingsHeader
        v-model:search-query="searchQuery"
        :title="$t('CANNED_MGMT.HEADER')"
        :description="$t('CANNED_MGMT.DESCRIPTION')"
        :link-text="$t('CANNED_MGMT.LEARN_MORE')"
        :search-placeholder="$t('CANNED_MGMT.SEARCH_PLACEHOLDER')"
        feature-name="canned_responses"
      >
        <template #tabs>
          <TabBar
            :tabs="tabs"
            :initial-active-tab="activeTabIndex"
            @tab-changed="activeTab = $event.key"
          />
        </template>
        <template #actions>
          <Button
            :label="$t('CANNED_MGMT.HEADER_BTN_TXT')"
            size="sm"
            @click="openAddPopup"
          />
        </template>
      </BaseSettingsHeader>
    </template>

    <template #body>
      <BaseTable
        :headers="tableHeaders"
        :items="filteredRecords"
        :no-data-message="noDataMessage"
      >
        <template #header-0>
          <button
            class="flex items-center gap-2 p-0 cursor-pointer"
            @click="toggleSort"
          >
            <span class="mb-0">
              {{ tableHeaders[0] }}
            </span>
            <Icon
              class="size-5 text-n-slate-11 flex-shrink-0"
              :icon="
                sortOrder === 'desc'
                  ? 'i-woot-sort-descending'
                  : 'i-woot-sort-ascending'
              "
            />
          </button>
        </template>
        <template #header-1>
          {{ tableHeaders[1] }}
        </template>

        <template #row="{ items }">
          <BaseTableRow
            v-for="cannedItem in items"
            :key="cannedItem.short_code"
            :item="cannedItem"
          >
            <template #default>
              <BaseTableCell class="max-w-0">
                <div class="flex flex-col gap-2 min-w-0">
                  <div class="flex items-center gap-2 min-w-0">
                    <span class="text-heading-3 text-n-slate-12 truncate">
                      {{ cannedItem.short_code }}
                    </span>
                    <Label
                      compact
                      :label="
                        cannedItem.visibility === VISIBILITY.PERSONAL
                          ? $t('CANNED_MGMT.VISIBILITY.PERSONAL.BADGE')
                          : $t('CANNED_MGMT.VISIBILITY.SHARED.BADGE')
                      "
                      :color="
                        cannedItem.visibility === VISIBILITY.PERSONAL
                          ? 'blue'
                          : 'slate'
                      "
                    />
                  </div>
                  <p
                    :dir="getTextDirection(cannedItem.content)"
                    class="text-body-main text-n-slate-11 line-clamp-5"
                  >
                    {{ isolateNumbers(getPlainText(cannedItem.content)) }}
                  </p>
                </div>
              </BaseTableCell>

              <BaseTableCell align="end" class="w-24">
                <div class="flex gap-3 justify-end flex-shrink-0">
                  <Button
                    v-tooltip.top="$t('CANNED_MGMT.EDIT.BUTTON_TEXT')"
                    icon="i-woot-edit-pen"
                    slate
                    sm
                    @click="openEditPopup(cannedItem)"
                  />
                  <Button
                    v-tooltip.top="$t('CANNED_MGMT.DELETE.BUTTON_TEXT')"
                    icon="i-woot-bin"
                    slate
                    sm
                    class="hover:enabled:text-n-ruby-11 hover:enabled:bg-n-ruby-2"
                    :is-loading="loading[cannedItem.id]"
                    @click="openDeletePopup(cannedItem)"
                  />
                </div>
              </BaseTableCell>
            </template>
          </BaseTableRow>
        </template>
      </BaseTable>
    </template>
    <CannedResponseDialog
      v-if="showAddPopup"
      :canned-response="newResponse"
      @close="hideAddPopup"
    />
    <CannedResponseDialog
      v-if="showEditPopup"
      :canned-response="activeResponse"
      @close="hideEditPopup"
    />

    <woot-delete-modal
      v-model:show="showDeleteConfirmationPopup"
      :on-close="closeDeletePopup"
      :on-confirm="confirmDeletion"
      :title="$t('CANNED_MGMT.DELETE.CONFIRM.TITLE')"
      :message="$t('CANNED_MGMT.DELETE.CONFIRM.MESSAGE')"
      :message-value="deleteMessage"
      :confirm-text="deleteConfirmText"
      :reject-text="deleteRejectText"
    />
  </SettingsLayout>
</template>
