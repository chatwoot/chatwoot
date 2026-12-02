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

defineProps({ initialFilters: { type: Object, required: true } });
const emit = defineEmits(['close']);
const { t } = useI18n();
const store = useStore();
const router = useRouter();
const { accountId, accountScopedRoute } = useAccount();
const { isEnterprise } = useConfig();
const activity = ref(null);
const activityError = ref(false);
const submitting = ref(false);
const error = ref('');
let mounted = true;
const { run, isPending } = useAbortableRequest();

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

const noSelection = label => ({ id: 'none', name: t(label) });
const entities = getter =>
  store.getters[getter].map(item => ({
    id: item.id,
    name: item.name || item.title,
  }));
const filterOptions = computed(() => ({
  inbox_ids: entities('inboxes/getInboxes'),
  label_ids: [
    noSelection('CONVERSATION_EXPORT.NO_LABEL'),
    ...entities('labels/getLabels'),
  ],
  assignee_ids: [
    noSelection('CONVERSATION_EXPORT.UNASSIGNED'),
    ...entities('agents/getAgents'),
  ],
  team_ids: [
    noSelection('CONVERSATION_EXPORT.NO_TEAM'),
    ...entities('teams/getTeams'),
  ],
  statuses: ['open', 'pending', 'resolved', 'snoozed'].map(id => ({
    id,
    name: t(`DATA_EXPORTS.CONVERSATION_STATUS.${id}`),
  })),
  priorities: [
    noSelection('CONVERSATION_EXPORT.NO_PRIORITY'),
    ...['low', 'medium', 'high', 'urgent'].map(id => ({
      id,
      name: t(`CONVERSATION.PRIORITY.OPTIONS.${id.toUpperCase()}`),
    })),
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
    error.value = exception.response?.data?.message || t('DATA_EXPORTS.ERROR');
    if (exception.response?.status === 409) await refreshActivity();
  } finally {
    submitting.value = false;
  }
};

onMounted(async () => {
  refreshActivity();
  try {
    await Promise.all(
      ['inboxes/get', 'teams/get', 'labels/get', 'agents/get'].map(action =>
        store.dispatch(action)
      )
    );
  } catch {
    error.value = t('CONVERSATION_EXPORT.CHOICES_ERROR');
  }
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
    :history-route="historyRoute"
    :entry-route="entryRoute"
    :submitting="submitting"
    :error="error"
    @refresh="refreshActivity"
    @close="emit('close')"
    @submit="submit"
  />
</template>
