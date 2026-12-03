<script setup>
import { computed, nextTick, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import FilterSelect from 'dashboard/components-next/filter/inputs/FilterSelect.vue';
import MultiSelect from 'dashboard/components-next/filter/inputs/MultiSelect.vue';
import { dateSelection } from './selection';
import { useExportLabels } from './useExportLabels';

const props = defineProps({ options: { type: Object, required: true } });
const draft = defineModel({ type: Object, required: true });
const { fieldLabels, dateModeLabels } = useExportLabels();
const section = ref(null);
const addButton = ref(null);
const fields = computed(() => Object.keys(draft.value));
const availableFields = computed(() =>
  ['created_at', ...Object.keys(props.options)]
    .filter(key => !fields.value.includes(key))
    .map(value => ({ value, label: fieldLabels.value[value] }))
);
const dateModes = computed(() =>
  ['before', 'after', 'between'].map(value => ({
    value,
    label: dateModeLabels.value[value],
  }))
);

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
const updateDate = (part, value) => {
  updateField('created_at', { ...draft.value.created_at, [part]: value });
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
  <section ref="section" class="flex flex-col items-start gap-3">
    <h4 class="text-sm font-medium text-n-slate-12">
      {{ $t('CONVERSATION_EXPORT.FILTERS') }}
    </h4>
    <div
      v-for="key in fields"
      :key="key"
      :data-filter="key"
      role="group"
      :aria-label="fieldLabels[key]"
      class="flex flex-wrap items-center gap-2"
    >
      <span class="text-sm font-medium text-n-slate-11">
        {{ fieldLabels[key] }}
      </span>
      <template v-if="key === 'created_at'">
        <FilterSelect
          :model-value="draft[key].mode"
          :options="dateModes"
          @update:model-value="updateDate('mode', $event)"
        />
        <Input
          :model-value="draft[key].start"
          type="date"
          size="sm"
          :aria-label="$t('CONVERSATION_EXPORT.DATE')"
          @update:model-value="updateDate('start', $event)"
        />
        <Input
          v-if="draft[key].mode === 'between'"
          :model-value="draft[key].end"
          type="date"
          size="sm"
          :min="draft[key].start"
          :aria-label="$t('CONVERSATION_EXPORT.END_DATE')"
          @update:model-value="updateDate('end', $event)"
        />
      </template>
      <MultiSelect
        v-else
        :model-value="draft[key]"
        :options="optionsFor(key)"
        dropdown-max-height="max-h-56"
        @update:model-value="updateField(key, $event)"
      />
      <Button
        sm
        ghost
        slate
        icon="i-lucide-x"
        :aria-label="
          $t('CONVERSATION_EXPORT.REMOVE_FILTER', { field: fieldLabels[key] })
        "
        @click="removeField(key)"
      />
    </div>
    <div class="flex items-center gap-2">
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
      <Button
        v-if="fields.length"
        sm
        ghost
        slate
        :label="$t('FILTER.CLEAR_BUTTON_LABEL')"
        @click="clearFilters"
      />
    </div>
  </section>
</template>
