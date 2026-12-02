<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ReorderableMultiSelect from 'dashboard/components-next/combobox/ReorderableMultiSelect.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import ExportFilters from './ExportFilters.vue';
import catalog from './columns.json';
import { useExportLabels } from './useExportLabels';
import { DATE_FIELDS, dateSelection, exportFilters } from './selection';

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
const dates = ref(
  Object.fromEntries(
    DATE_FIELDS.map(key => [key, dateSelection(props.initialFilters[key])])
  )
);
const choices = ref(
  Object.fromEntries(
    Object.entries(props.options).map(([key, items]) => [
      key,
      (props.initialFilters[key] || []).map(
        id => items.find(item => item.id === id) || { id, name: String(id) }
      ),
    ])
  )
);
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
const filters = computed(() => exportFilters(dates.value, choices.value));
const selection = computed(
  () =>
    filters.value && {
      data_type: 'conversations',
      filters: filters.value,
      columns: columns.value,
      include_message_history: history.value,
    }
);
const rows = ref([]);
const previewError = ref(false);
const { run, abort, isPending } = useAbortableRequest();
async function previewSelection() {
  abort();
  rows.value = [];
  previewError.value = false;
  if (!selection.value) return;
  try {
    await run(async signal => {
      const result = await props.preview(selection.value, signal);
      if (!signal.aborted) rows.value = result.rows;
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
    <div class="flex flex-col gap-4 text-sm text-n-slate-12">
      <ExportFilters
        ref="filtersPanel"
        v-model:dates="dates"
        v-model:choices="choices"
        :options="options"
      />
      <details class="rounded-lg border border-n-weak px-4 py-3">
        <summary class="cursor-pointer font-medium">
          {{
            $t('CONVERSATION_EXPORT.SELECT_COLUMNS', { count: columns.length })
          }}
        </summary>
        <p class="my-3 text-n-slate-11">
          {{ $t('CONVERSATION_EXPORT.REQUIRED_ID') }}
        </p>
        <ReorderableMultiSelect
          v-model="optionalColumns"
          :options="columnOptions"
          :max="columnOptions.length"
          :add-label="$t('CONVERSATION_EXPORT.ADD_COLUMN')"
          :search-placeholder="$t('CONVERSATION_EXPORT.SEARCH_COLUMNS')"
        />
      </details>
      <label class="flex cursor-pointer items-center gap-2 font-medium">
        <Checkbox v-model="history" />
        <span>{{ $t('CONVERSATION_EXPORT.HISTORY') }}</span>
      </label>
      <p class="text-n-slate-11">
        {{
          history
            ? $t('CONVERSATION_EXPORT.ZIP')
            : $t('CONVERSATION_EXPORT.CSV')
        }}
      </p>
      <h3 class="font-medium">{{ $t('CONVERSATION_EXPORT.PREVIEW') }}</h3>
      <p v-if="!selection" role="status">
        {{ $t('CONVERSATION_EXPORT.INVALID_DATES') }}
      </p>
      <p v-else-if="isPending" role="status">
        {{ $t('CONVERSATION_EXPORT.LOADING') }}
      </p>
      <div v-else-if="previewError" role="alert">
        {{ $t('CONVERSATION_EXPORT.PREVIEW_ERROR') }}
        <Button
          ghost
          size="xs"
          :label="$t('DATA_EXPORTS.RETRY')"
          @click="previewSelection"
        />
      </div>
      <div v-else-if="!rows.length">
        {{ $t('CONVERSATION_EXPORT.EMPTY') }}
        <Button
          ghost
          size="xs"
          :label="$t('CONVERSATION_EXPORT.EDIT_FILTERS')"
          @click="filtersPanel.open()"
        />
      </div>
      <div v-else class="overflow-x-auto rounded-lg border border-n-weak">
        <table class="w-full text-start text-sm">
          <thead>
            <tr>
              <th
                v-for="key in columns"
                :key="key"
                scope="col"
                class="whitespace-nowrap bg-n-slate-2 p-2 text-start"
              >
                {{ columnLabels[key] }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in rows" :key="row.conversation_display_id">
              <td
                v-for="key in columns"
                :key="key"
                class="whitespace-nowrap border-t border-n-weak p-2"
              >
                {{ Array.isArray(row[key]) ? row[key].join(', ') : row[key] }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p class="text-n-slate-11">{{ $t('CONVERSATION_EXPORT.UTC') }}</p>
      <RouterLink :to="historyRoute" class="text-n-iris-11 underline">
        {{ $t('CONVERSATION_EXPORT.PREVIOUS') }}
      </RouterLink>
      <div v-if="activityError" role="alert">
        {{ $t('CONVERSATION_EXPORT.ACTIVE_ERROR') }}
        <Button
          ghost
          size="xs"
          :label="$t('DATA_EXPORTS.RETRY')"
          @click="emit('refresh')"
        />
      </div>
      <div v-if="activity?.payload.length" class="space-y-2">
        <h3 class="font-medium">{{ $t('CONVERSATION_EXPORT.ACTIVE') }}</h3>
        <RouterLink
          v-for="entry in activity.payload"
          :key="entry.id"
          :to="entryRoute(entry.id)"
          class="block text-n-iris-11 underline"
        >
          <span>{{ entry.name }}</span>
          <span class="ms-1">{{
            entry.status === 'pending'
              ? $t('DATA_IMPORTS.STATUS.PENDING')
              : $t('DATA_IMPORTS.STATUS.PROCESSING')
          }}</span>
          <span v-if="entry.total_records != null">{{
            $t('CONVERSATION_EXPORT.COUNTS', {
              done: entry.processed_records,
              total: entry.total_records,
            })
          }}</span>
        </RouterLink>
      </div>
      <p v-if="atLimit" role="status">
        {{
          $t('CONVERSATION_EXPORT.LIMIT', { count: activity.capacity.limit })
        }}
      </p>
      <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    </div>
    <template #footer>
      <div class="flex items-center justify-end gap-3">
        <Button
          ghost
          slate
          :label="$t('GENERAL.CANCEL')"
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
    </template>
  </SidePanel>
</template>
