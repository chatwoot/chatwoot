<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ExportColumns from './ExportColumns.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import {
  BaseTable,
  BaseTableCell,
  BaseTableRow,
} from 'dashboard/components-next/table';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import ExportFilters from './ExportFilters.vue';
import catalog from './columns.json';
import { useExportLabels } from './useExportLabels';
import { exportFilters, initialFilterDraft } from './selection';

const props = defineProps({
  initialFilters: { type: Object, required: true },
  options: { type: Object, required: true },
  availableColumns: { type: Array, required: true },
  preview: { type: Function, required: true },
  activity: { type: Object, default: null },
  activityError: { type: Boolean, default: false },
  submitting: { type: Boolean, default: false },
  error: { type: String, default: '' },
  historyRoute: { type: Object, required: true },
  entryRoute: { type: Function, required: true },
});
const emit = defineEmits(['close', 'submit', 'refresh']);
const { columnLabels } = useExportLabels();
const panel = ref(null);
const filtersPanel = ref(null);
const draft = ref(initialFilterDraft(props.initialFilters, props.options));
const [requiredColumn, ...defaults] = catalog.defaults;
const optionalColumns = ref(defaults);
const columns = computed(() => [requiredColumn, ...optionalColumns.value]);
const columnOptions = computed(() =>
  props.availableColumns
    .filter(key => key !== requiredColumn)
    .map(value => ({
      value,
      label: columnLabels.value[value],
    }))
);
watch(
  () => props.availableColumns,
  available => {
    optionalColumns.value = optionalColumns.value.filter(key =>
      available.includes(key)
    );
  }
);
const history = ref(false);
const filters = computed(() => exportFilters(draft.value));
const selection = computed(
  () =>
    filters.value && {
      data_type: 'conversations',
      filters: filters.value,
      columns: columns.value,
      include_message_history: history.value,
    }
);
const EMPTY_CELL = '—';
const loaded = ref({ columns: [], rows: [] });
const isEmptyCell = value =>
  value == null || value === '' || (Array.isArray(value) && !value.length);
const previewError = ref(false);
const { run, abort, isPending } = useAbortableRequest();
async function previewSelection() {
  abort();
  previewError.value = false;
  if (!selection.value) return;
  const requested = selection.value.columns;
  try {
    await run(async signal => {
      const result = await props.preview(selection.value, signal);
      if (!signal.aborted)
        loaded.value = { columns: requested, rows: result.rows };
    });
  } catch {
    previewError.value = true;
  }
}
watch(selection, previewSelection, { immediate: true });
const atLimit = computed(
  () =>
    props.activity &&
    props.activity.capacity.in_use >= props.activity.capacity.limit
);
const canExport = computed(
  () =>
    !previewError.value &&
    selection.value &&
    props.activity &&
    !atLimit.value &&
    !props.submitting &&
    !isPending.value &&
    !props.activityError
);
const submit = () => {
  if (canExport.value) emit('submit', selection.value);
};
onMounted(() => panel.value.open());
</script>

<template>
  <SidePanel
    ref="panel"
    :title="$t('CONVERSATION_EXPORT.TITLE')"
    width="3xl"
    @close="emit('close')"
  >
    <div class="flex flex-col gap-5">
      <ExportFilters ref="filtersPanel" v-model="draft" :options="options" />
      <section class="flex flex-col gap-2">
        <div class="border rounded-xl border-n-weak">
          <div
            class="flex flex-col gap-2 py-2.5 ps-4 pe-3 sm:flex-row sm:items-center sm:justify-between"
          >
            <h4 class="min-w-0 truncate text-heading-3 text-n-slate-12">
              {{ $t('CONVERSATION_EXPORT.PREVIEW') }}
            </h4>
            <ExportColumns
              v-model="optionalColumns"
              class="shrink-0"
              :options="columnOptions"
              :required-label="columnLabels[requiredColumn]"
            />
          </div>
          <p
            v-if="!selection"
            role="status"
            class="px-4 py-3 m-0 border-t border-n-weak text-body-main text-n-slate-11"
          >
            {{ $t('CONVERSATION_EXPORT.INCOMPLETE_FILTER') }}
          </p>
          <div
            v-else-if="previewError"
            role="alert"
            class="flex flex-wrap items-center gap-2 px-4 py-2 border-t border-n-weak text-body-main text-n-ruby-11"
          >
            {{ $t('CONVERSATION_EXPORT.PREVIEW_ERROR') }}
            <Button
              ghost
              size="xs"
              :label="$t('DATA_EXPORTS.RETRY')"
              @click="previewSelection"
            />
          </div>
          <p
            v-else-if="isPending && !loaded.rows.length"
            role="status"
            class="flex items-center gap-2 px-4 py-3 m-0 border-t border-n-weak text-body-main text-n-slate-11"
          >
            <Spinner :size="16" />
            {{ $t('CONVERSATION_EXPORT.LOADING') }}
          </p>
          <div
            v-else-if="!loaded.rows.length"
            class="flex flex-wrap items-center gap-2 px-4 py-2 border-t border-n-weak text-body-main text-n-slate-11"
          >
            {{ $t('CONVERSATION_EXPORT.EMPTY') }}
            <Button
              ghost
              size="xs"
              :label="$t('CONVERSATION_EXPORT.EDIT_FILTERS')"
              @click="filtersPanel.open()"
            />
          </div>
          <div
            v-else
            tabindex="0"
            role="region"
            :aria-label="$t('CONVERSATION_EXPORT.PREVIEW')"
            :aria-busy="isPending"
            class="overflow-x-auto transition-opacity rounded-b-xl [&_thead]:bg-n-slate-2 [&_th]:py-2.5 [&_th]:ps-4 [&_th]:normal-case [&_th]:whitespace-nowrap"
            :class="{ 'opacity-60': isPending }"
          >
            <BaseTable
              :headers="loaded.columns.map(key => columnLabels[key])"
              :items="loaded.rows"
            >
              <template #row="{ items }">
                <BaseTableRow
                  v-for="row in items"
                  :key="row.conversation_display_id"
                  :item="row"
                >
                  <BaseTableCell
                    v-for="key in loaded.columns"
                    :key="key"
                    class="ps-4 whitespace-nowrap text-n-slate-12"
                  >
                    <span
                      v-if="isEmptyCell(row[key])"
                      role="img"
                      :aria-label="$t('CONVERSATION_EXPORT.NO_VALUE')"
                      :title="$t('CONVERSATION_EXPORT.NO_VALUE')"
                      class="text-n-slate-10"
                    >
                      {{ EMPTY_CELL }}
                    </span>
                    <template v-else>
                      {{
                        Array.isArray(row[key]) ? row[key].join(', ') : row[key]
                      }}
                    </template>
                  </BaseTableCell>
                </BaseTableRow>
              </template>
            </BaseTable>
          </div>
        </div>
        <p class="m-0 text-label-small text-n-slate-11">
          {{ $t('CONVERSATION_EXPORT.UTC') }}
        </p>
      </section>
      <div class="flex flex-col gap-1">
        <label
          class="flex items-center gap-2 m-0 cursor-pointer text-heading-3 text-n-slate-12"
        >
          <Checkbox v-model="history" />
          {{ $t('CONVERSATION_EXPORT.HISTORY') }}
        </label>
        <p class="m-0 ms-6 text-body-main text-n-slate-11">
          {{
            history
              ? $t('CONVERSATION_EXPORT.ZIP')
              : $t('CONVERSATION_EXPORT.CSV')
          }}
        </p>
      </div>
      <Banner
        v-if="activityError"
        role="alert"
        color="ruby"
        :action-label="$t('DATA_EXPORTS.RETRY')"
        @action="emit('refresh')"
      >
        {{ $t('CONVERSATION_EXPORT.ACTIVE_ERROR') }}
      </Banner>
      <section v-if="activity?.payload.length" class="flex flex-col gap-2">
        <h4 class="text-heading-3 text-n-slate-12">
          {{ $t('CONVERSATION_EXPORT.ACTIVE') }}
        </h4>
        <RouterLink
          v-for="entry in activity.payload"
          :key="entry.id"
          :to="entryRoute(entry.id)"
          class="flex items-center gap-3 px-3 py-2 rounded-lg bg-n-alpha-2 hover:bg-n-alpha-3"
        >
          <span
            class="flex-grow min-w-0 truncate text-body-main text-n-slate-12"
          >
            {{ entry.name }}
          </span>
          <span class="shrink-0 text-label-small text-n-slate-11">
            {{
              entry.status === 'pending'
                ? $t('DATA_IMPORTS.STATUS.PENDING')
                : $t('DATA_IMPORTS.STATUS.PROCESSING')
            }}
          </span>
          <span
            v-if="entry.total_records != null"
            class="shrink-0 tabular-nums text-label-small text-n-slate-11"
          >
            {{
              $t('CONVERSATION_EXPORT.COUNTS', {
                done: entry.processed_records,
                total: entry.total_records,
              })
            }}
          </span>
        </RouterLink>
      </section>
      <Banner v-if="atLimit" role="status" color="amber">
        {{
          $t('CONVERSATION_EXPORT.LIMIT', { count: activity.capacity.limit })
        }}
      </Banner>
      <Banner v-if="error" role="alert" color="ruby">{{ error }}</Banner>
    </div>
    <template #footer>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <RouterLink
          :to="historyRoute"
          class="text-body-main text-n-blue-11 hover:underline"
        >
          {{ $t('CONVERSATION_EXPORT.PREVIOUS') }}
        </RouterLink>
        <div class="flex items-center gap-3 ms-auto">
          <Button
            ghost
            slate
            :label="$t('DATA_EXPORTS.CANCEL')"
            @click="panel.close()"
          />
          <Button
            :label="
              selection && !Object.keys(filters).length
                ? $t('CONVERSATION_EXPORT.EXPORT_ALL')
                : $t('CONVERSATION_EXPORT.EXPORT')
            "
            :disabled="!canExport"
            :is-loading="submitting"
            @click="submit"
          />
        </div>
      </div>
    </template>
  </SidePanel>
</template>
