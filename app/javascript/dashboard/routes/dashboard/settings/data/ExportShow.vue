<script setup>
import {
  computed,
  ref,
  onActivated,
  onDeactivated,
  onBeforeUnmount,
} from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import DataExportsAPI from 'dashboard/api/dataExports';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import DataOperationStatus from './components/DataOperationStatus.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import { POLL_INTERVAL_MS, formatDate } from './importStatus';
import { exportErrorMessage } from './exportError';

const route = useRoute();
const { t } = useI18n();
const dataExport = ref(null);
const loading = ref(true);
const busy = ref(false);
const refreshing = ref(false);
const loadError = ref(false);
let timer;
let active = false;
let generation = 0;
const running = computed(() =>
  ['pending', 'processing'].includes(dataExport.value?.status)
);
const percent = computed(() =>
  dataExport.value?.total_records
    ? Math.min(
        100,
        Math.round(
          (dataExport.value.processed_records * 100) /
            dataExport.value.total_records
        )
      )
    : undefined
);

const conversations = computed(
  () => dataExport.value?.data_type === 'conversations'
);
const selectionSummary = computed(() => {
  const options = dataExport.value?.export_options || {};
  if (conversations.value)
    return Object.keys(options.filters || {}).length
      ? t('CONVERSATION_EXPORT.FILTERED')
      : t('CONVERSATION_EXPORT.ALL');
  return options.scope_name || options.label || t('DATA_EXPORTS.ALL_CONTACTS');
});
const expired = computed(
  () =>
    dataExport.value?.artifacts_expired_at ||
    (dataExport.value?.expires_at &&
      Date.parse(dataExport.value.expires_at) <= Date.now())
);

const recordProgress = computed(() => {
  const { processed_records: done, total_records: total } = dataExport.value;
  return conversations.value
    ? t('DATA_EXPORTS.CONVERSATION_COUNT', { done, total })
    : t('DATA_EXPORTS.CONTACT_COUNT', { done, total });
});

const summaryItems = computed(() => [
  {
    label: t('DATA_EXPORTS.SELECTION'),
    icon: 'i-lucide-users',
    value: selectionSummary.value,
  },
  {
    label: t('DATA_IMPORTS.DETAIL.CREATED'),
    icon: 'i-lucide-calendar',
    value: formatDate(dataExport.value?.created_at),
  },
  {
    label: t('DATA_IMPORTS.DETAIL.INITIATED_BY'),
    icon: 'i-lucide-user',
    value: dataExport.value?.initiated_by?.name || '-',
  },
]);

const refresh = async () => {
  if (refreshing.value || busy.value) return;
  refreshing.value = true;
  const current = generation;
  try {
    const response = await DataExportsAPI.show(route.params.dataExportId);
    if (active && current === generation) {
      dataExport.value = response.data;
      loadError.value = false;
    }
  } catch (error) {
    if (active && current === generation) {
      loadError.value = true;
      if ([401, 403, 404].includes(error.response?.status))
        dataExport.value = null;
    }
  } finally {
    if (current === generation) {
      refreshing.value = false;
      loading.value = false;
    }
  }
};
const download = async () => {
  if (busy.value) return;
  const current = generation;
  busy.value = true;
  try {
    const response = await DataExportsAPI.download(dataExport.value.id);
    if (active && current === generation)
      window.location.assign(response.data.download_url);
  } catch (error) {
    if (!active || current !== generation) return;
    useAlert(t('DATA_EXPORTS.DOWNLOAD_ERROR'));
    if ([401, 403, 404].includes(error.response?.status))
      dataExport.value = null;
    busy.value = false;
    refresh();
  } finally {
    if (current === generation) busy.value = false;
  }
};
const retry = async () => {
  if (busy.value) return;
  busy.value = true;
  generation += 1;
  const current = generation;
  refreshing.value = false;
  try {
    const response = await DataExportsAPI.retry(dataExport.value.id);
    if (!active || current !== generation) return;
    dataExport.value = response.data;
    loadError.value = false;
  } catch (error) {
    if (!active || current !== generation) return;
    useAlert(exportErrorMessage(error, t));
    busy.value = false;
    refresh();
  } finally {
    if (current === generation) busy.value = false;
  }
};
const stop = () => {
  active = false;
  dataExport.value = null;
  loading.value = true;
  busy.value = false;
  refreshing.value = false;
  generation += 1;
  window.clearInterval(timer);
};
onActivated(() => {
  active = true;
  refresh();
  timer = window.setInterval(() => {
    if (!document.hidden && running.value && !dataExport.value.stalled)
      refresh();
  }, POLL_INTERVAL_MS);
});
onDeactivated(stop);
onBeforeUnmount(stop);
</script>

<template>
  <SettingsLayout
    :is-loading="loading"
    :loading-message="$t('DATA_IMPORTS.LOADING')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="dataExport?.name || $t('DATA_EXPORTS.TITLE')"
        :back-button-label="$t('DATA_IMPORTS.DETAIL.BACK')"
      >
        <template #title>
          <div class="flex w-full flex-wrap items-center justify-between gap-4">
            <h1
              class="min-w-0 max-w-full break-words text-heading-1 text-n-slate-12"
            >
              {{ dataExport?.name || $t('DATA_EXPORTS.TITLE') }}
            </h1>
            <div class="flex shrink-0 items-center gap-2">
              <Button
                v-if="running"
                icon="i-lucide-refresh-cw"
                :aria-label="$t('DATA_IMPORTS.MONITOR.REFRESH')"
                :title="$t('DATA_IMPORTS.MONITOR.REFRESH')"
                slate
                outline
                size="sm"
                :is-loading="refreshing"
                @click="refresh"
              />
              <Button
                v-if="dataExport?.can_retry"
                :label="$t('DATA_EXPORTS.RETRY')"
                icon="i-lucide-rotate-ccw"
                slate
                outline
                size="sm"
                :is-loading="busy"
                @click="retry"
              />
              <Button
                v-if="dataExport?.downloadable"
                :label="$t('DATA_EXPORTS.DOWNLOAD')"
                icon="i-lucide-download"
                size="sm"
                :is-loading="busy"
                @click="download"
              />
            </div>
          </div>
        </template>
        <template #description>
          <DataOperationStatus v-if="dataExport" :status="dataExport.status" />
        </template>
      </BaseSettingsHeader>
    </template>
    <template #body>
      <Banner
        v-if="loadError"
        color="ruby"
        role="alert"
        class="mb-4"
        :action-label="$t('DATA_EXPORTS.RETRY')"
        :is-loading="refreshing"
        @action="refresh"
      >
        {{ $t('DATA_EXPORTS.LOAD_ERROR') }}
      </Banner>
      <div v-if="dataExport" class="flex flex-col gap-4">
        <dl
          class="grid gap-px overflow-hidden rounded-xl border border-n-weak bg-n-weak sm:grid-cols-3"
        >
          <div
            v-for="item in summaryItems"
            :key="item.label"
            class="flex min-w-0 flex-col gap-2 bg-n-solid-1 px-5 py-4"
          >
            <dt
              class="flex items-center gap-1.5 text-label-small text-n-slate-10"
            >
              <Icon :icon="item.icon" class="size-3.5 shrink-0" />
              {{ item.label }}
            </dt>
            <dd class="break-words text-body-main text-n-slate-12">
              {{ item.value }}
            </dd>
          </div>
        </dl>
        <section
          class="overflow-hidden rounded-xl border border-n-weak bg-n-solid-1"
        >
          <h2
            class="border-b border-n-weak px-5 py-4 text-heading-3 text-n-slate-12"
          >
            {{ $t('DATA_EXPORTS.PROGRESS') }}
          </h2>
          <div class="flex flex-col gap-3 px-5 py-4">
            <span class="text-label-small text-n-slate-11">{{
              $t('DATA_EXPORTS.TABLE.EXPORTED')
            }}</span>
            <div class="flex items-end justify-between gap-2">
              <span class="text-heading-1 tabular-nums text-n-slate-12">{{
                dataExport.processed_records.toLocaleString()
              }}</span>
              <span
                v-if="running && percent !== undefined"
                class="text-label-small tabular-nums text-n-slate-11"
              >
                {{ `${percent}%` }}
              </span>
            </div>
            <progress
              v-if="running"
              :value="percent"
              max="100"
              :aria-label="$t('DATA_EXPORTS.PROGRESS')"
              class="h-1.5 w-full appearance-none overflow-hidden rounded-full border-0 bg-n-slate-3 [&::-webkit-progress-bar]:rounded-full [&::-webkit-progress-bar]:bg-n-slate-3 [&::-webkit-progress-value]:rounded-full [&::-webkit-progress-value]:bg-n-brand [&::-moz-progress-bar]:bg-n-brand"
            />
            <p
              v-if="running && dataExport.total_records !== null"
              class="text-label-small text-n-slate-11"
            >
              {{ recordProgress }}
            </p>
          </div>
        </section>
        <div
          v-if="dataExport.downloadable"
          class="flex items-start gap-3 rounded-xl border border-n-weak bg-n-solid-1 px-5 py-4"
        >
          <span
            class="flex size-10 shrink-0 items-center justify-center rounded-lg bg-n-teal-3 text-n-teal-11"
          >
            <Icon icon="i-lucide-file-check" class="size-5" />
          </span>
          <div class="flex flex-col gap-1">
            <h2 class="text-heading-3 text-n-slate-12">
              {{ $t('DATA_EXPORTS.FILE_READY') }}
            </h2>
            <p class="text-body-main text-n-slate-11">
              {{
                dataExport.expires_at
                  ? $t('DATA_EXPORTS.EXPIRES', {
                      date: formatDate(dataExport.expires_at),
                    })
                  : $t('DATA_EXPORTS.RETENTION')
              }}
            </p>
          </div>
        </div>
        <Banner v-if="running && !dataExport.stalled">
          {{ $t('DATA_EXPORTS.IN_PROGRESS') }}
        </Banner>
        <Banner v-if="dataExport.error_message" color="ruby" role="alert">
          {{ dataExport.error_message }}
        </Banner>
        <Banner v-if="dataExport.stalled" color="amber" role="alert">
          {{ $t('DATA_EXPORTS.STALLED') }}
        </Banner>
        <Banner v-if="expired" color="amber">
          {{ $t('DATA_EXPORTS.EXPIRED') }}
        </Banner>
      </div>
    </template>
  </SettingsLayout>
</template>
