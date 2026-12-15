<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useEventListener, useIntervalFn } from '@vueuse/core';
import { useStore } from 'dashboard/composables/store';
import { useConfig } from 'dashboard/composables/useConfig';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import DataExportsAPI from 'dashboard/api/dataExports';
import ConversationExportDrawer from './ConversationExportDrawer.vue';
import catalog from './columns.json';
import { POLL_INTERVAL_MS } from '../../data/importStatus';
import { exportErrorMessage } from '../../data/exportError';

defineProps({ initialFilters: { type: Object, required: true } });
const emit = defineEmits(['close']);
const { t } = useI18n();
const store = useStore();
const router = useRouter();
const { accountId, accountScopedRoute } = useAccount();
const { isEnterprise } = useConfig();
const activity = ref(null);
const activityError = ref(false);
const choicesError = ref(false);
const submitting = ref(false);
const error = ref('');
let mounted = true;
const { run, abort, isPending } = useAbortableRequest();

const historyRoute = computed(() =>
  accountScopedRoute('settings_data_imports', {}, { tab: 'export' })
);
const entryRoute = dataExportId =>
  accountScopedRoute('settings_data_export_show', { dataExportId });
const enabled = flag =>
  store.getters['accounts/isFeatureEnabledonAccount'](accountId.value, flag);
const availableColumns = computed(() => [
  ...catalog.base,
  ...(isEnterprise && enabled(FEATURE_FLAGS.CAPTAIN) ? catalog.captain : []),
  ...(isEnterprise && enabled(FEATURE_FLAGS.SLA) ? catalog.sla : []),
]);

const noSelection = name => ({ id: 'none', name });
const entities = getter =>
  store.getters[getter].map(item => ({
    id: item.id,
    name: item.name || item.title,
  }));
const filterOptions = computed(() => ({
  inbox_ids: entities('inboxes/getInboxes'),
  label_ids: [
    noSelection(t('CONVERSATION_EXPORT.NO_LABEL')),
    ...entities('labels/getLabels'),
  ],
  assignee_ids: [
    noSelection(t('CONVERSATION_EXPORT.UNASSIGNED')),
    ...entities('agents/getAgents'),
  ],
  team_ids: [
    noSelection(t('CONVERSATION_EXPORT.NO_TEAM')),
    ...entities('teams/getTeams'),
  ],
  statuses: [
    { id: 'open', name: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.open.TEXT') },
    {
      id: 'pending',
      name: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.pending.TEXT'),
    },
    {
      id: 'resolved',
      name: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.resolved.TEXT'),
    },
    {
      id: 'snoozed',
      name: t('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.snoozed.TEXT'),
    },
  ],
  priorities: [
    noSelection(t('CONVERSATION_EXPORT.NO_PRIORITY')),
    { id: 'low', name: t('CONVERSATION.PRIORITY.OPTIONS.LOW') },
    { id: 'medium', name: t('CONVERSATION.PRIORITY.OPTIONS.MEDIUM') },
    { id: 'high', name: t('CONVERSATION.PRIORITY.OPTIONS.HIGH') },
    { id: 'urgent', name: t('CONVERSATION.PRIORITY.OPTIONS.URGENT') },
  ],
}));

const preview = async (selection, signal) =>
  (await DataExportsAPI.preview(selection, signal)).data;
const refreshActivity = async () => {
  try {
    await run(async signal => {
      const response = await DataExportsAPI.get({ status: 'active', signal });
      if (signal.aborted) return;
      activity.value = response.data;
      activityError.value = false;
    });
  } catch {
    activity.value = null;
    activityError.value = true;
  }
};
const poll = () => {
  if (!document.hidden && !isPending.value) refreshActivity();
};
useIntervalFn(poll, POLL_INTERVAL_MS);
useEventListener(document, 'visibilitychange', poll);

const submit = async selection => {
  if (submitting.value) return;
  submitting.value = true;
  error.value = '';
  try {
    const { data } = await DataExportsAPI.create(selection);
    if (mounted) await router.push(entryRoute(data.id));
  } catch (exception) {
    if (!mounted) return;
    const response = exception.response?.data;
    if (response?.code === 'export_limit_reached') {
      abort();
      activity.value = response;
      activityError.value = false;
      if (response.capacity.in_use < response.capacity.limit)
        error.value = exportErrorMessage(exception, t);
    } else {
      error.value = exportErrorMessage(exception, t);
    }
  } finally {
    submitting.value = false;
  }
};

const loadFilterChoices = async () => {
  choicesError.value = false;
  const results = await Promise.allSettled(
    ['inboxes/get', 'teams/get', 'labels/get', 'agents/get'].map(action =>
      store.dispatch(action)
    )
  );
  choicesError.value = results.some(
    result => result.status === 'rejected' || result.value === false
  );
};

onMounted(() => {
  refreshActivity();
  loadFilterChoices();
});
onBeforeUnmount(() => {
  mounted = false;
});
</script>

<template>
  <ConversationExportDrawer
    :initial-filters="initialFilters"
    :options="filterOptions"
    :available-columns="availableColumns"
    :preview="preview"
    :activity="activity"
    :activity-error="activityError"
    :choices-error="choicesError"
    :history-route="historyRoute"
    :entry-route="entryRoute"
    :submitting="submitting"
    :error="error"
    @refresh="refreshActivity"
    @retry-choices="loadFilterChoices"
    @close="emit('close')"
    @submit="submit"
  />
</template>
