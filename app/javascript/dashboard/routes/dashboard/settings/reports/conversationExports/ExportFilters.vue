<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import FilterSelect from 'dashboard/components-next/filter/inputs/FilterSelect.vue';
import MultiSelect from 'dashboard/components-next/filter/inputs/MultiSelect.vue';
import { DATE_RANGE_TYPES } from 'dashboard/components/ui/DatePicker/helpers/DatePickerHelper';
import { DATE_PRESETS, dateSelection, presetSelection } from './selection';
import { useExportLabels } from './useExportLabels';

const props = defineProps({ options: { type: Object, required: true } });
const draft = defineModel({ type: Object, required: true });
const { t } = useI18n();
const { fieldLabels, dateModeLabels } = useExportLabels();
const section = ref(null);
const addButton = ref(null);
const fields = computed(() => Object.keys(draft.value));
const availableFields = computed(() =>
  ['created_at', ...Object.keys(props.options)]
    .filter(key => !fields.value.includes(key))
    .map(value => ({ value, label: fieldLabels.value[value] }))
);
const dateModes = computed(() => [
  {
    value: DATE_RANGE_TYPES.LAST_7_DAYS,
    label: t('DATE_PICKER.DATE_RANGE_OPTIONS.LAST_7_DAYS'),
  },
  {
    value: DATE_RANGE_TYPES.LAST_30_DAYS,
    label: t('DATE_PICKER.DATE_RANGE_OPTIONS.LAST_30_DAYS'),
  },
  {
    value: DATE_RANGE_TYPES.LAST_3_MONTHS,
    label: t('DATE_PICKER.DATE_RANGE_OPTIONS.LAST_3_MONTHS'),
  },
  {
    value: DATE_RANGE_TYPES.LAST_6_MONTHS,
    label: t('DATE_PICKER.DATE_RANGE_OPTIONS.LAST_6_MONTHS'),
  },
  {
    value: DATE_RANGE_TYPES.LAST_YEAR,
    label: t('DATE_PICKER.DATE_RANGE_OPTIONS.LAST_YEAR'),
  },
  ...['between', 'before', 'after'].map(value => ({
    value,
    label: dateModeLabels.value[value],
  })),
]);
const isPreset = mode => DATE_PRESETS.includes(mode);

// An inherited ID is still a valid selection while the account's options load.
const optionsFor = key => {
  const options = props.options[key];
  const ids = new Set(options.map(item => item.id));
  const missing = draft.value[key].filter(item => !ids.has(item.id));
  return [...options, ...missing];
};

const focusFilters = () => {
  const button = addButton.value?.$el || section.value.querySelector('button');
  button?.focus();
};
const updateField = (key, value) => {
  draft.value = { ...draft.value, [key]: value };
};
const updateDateMode = mode => {
  updateField(
    'created_at',
    isPreset(mode) ? presetSelection(mode) : { ...draft.value.created_at, mode }
  );
};
const updateDate = (part, value) => {
  const { mode } = draft.value.created_at;
  updateField('created_at', {
    ...draft.value.created_at,
    mode: isPreset(mode) ? 'between' : mode,
    [part]: value,
  });
};
const addField = async key => {
  updateField(key, key === 'created_at' ? dateSelection() : []);
  await nextTick();
  section.value.querySelector(`[data-filter="${key}"] button`)?.focus();
};
const removeField = async key => {
  const remaining = { ...draft.value };
  delete remaining[key];
  draft.value = remaining;
  await nextTick();
  focusFilters();
};
const clearFilters = async () => {
  draft.value = {};
  await nextTick();
  focusFilters();
};
defineExpose({ open: focusFilters });
</script>

<template>
  <section ref="section" class="flex flex-col items-start gap-4 md:gap-3">
    <div class="flex items-center justify-between w-full gap-2 min-h-6">
      <h4 class="text-heading-3 text-n-slate-12">
        {{ $t('CONVERSATION_EXPORT.FILTERS') }}
      </h4>
      <Button
        v-if="fields.length"
        xs
        ghost
        slate
        class="-me-2"
        :label="$t('FILTER.CLEAR_BUTTON_LABEL')"
        @click="clearFilters"
      />
    </div>
    <div
      v-for="key in fields"
      :key="key"
      :data-filter="key"
      role="group"
      :aria-label="fieldLabels[key]"
      class="grid w-full grid-cols-[minmax(0,1fr)_auto_auto] items-center gap-2 md:flex"
    >
      <span class="text-body-main text-n-slate-11 md:w-44 md:shrink-0">
        {{ fieldLabels[key] }}
      </span>
      <template v-if="key === 'created_at'">
        <FilterSelect
          :model-value="draft[key].mode"
          :options="dateModes"
          @update:model-value="updateDateMode"
        />
        <div class="flex col-span-3 row-start-2 gap-2">
          <Input
            :model-value="draft[key].start"
            type="date"
            size="sm"
            class="flex-1 md:flex-none"
            :aria-label="$t('CONVERSATION_EXPORT.DATE')"
            @update:model-value="updateDate('start', $event)"
          />
          <Input
            v-if="!['before', 'after'].includes(draft[key].mode)"
            :model-value="draft[key].end"
            type="date"
            size="sm"
            class="flex-1 md:flex-none"
            :min="draft[key].start"
            :aria-label="$t('CONVERSATION_EXPORT.END_DATE')"
            @update:model-value="updateDate('end', $event)"
          />
        </div>
      </template>
      <MultiSelect
        v-else
        :model-value="draft[key]"
        :options="optionsFor(key)"
        class="col-span-3 row-start-2"
        dropdown-max-height="max-h-56"
        @update:model-value="updateField(key, $event)"
      />
      <Button
        xs
        ghost
        slate
        icon="i-lucide-x"
        class="col-start-3 row-start-1 -me-1"
        :aria-label="
          $t('CONVERSATION_EXPORT.REMOVE_FILTER', { field: fieldLabels[key] })
        "
        @click="removeField(key)"
      />
    </div>
    <FilterSelect
      v-if="availableFields.length"
      model-value=""
      :options="availableFields"
      @update:model-value="addField"
    >
      <template #trigger="{ toggle, isOpen }">
        <Button
          ref="addButton"
          :aria-expanded="isOpen"
          sm
          faded
          slate
          icon="i-lucide-list-filter-plus"
          :label="$t('FILTER.ADD_NEW_FILTER')"
          @click="toggle"
        />
      </template>
    </FilterSelect>
  </section>
</template>
