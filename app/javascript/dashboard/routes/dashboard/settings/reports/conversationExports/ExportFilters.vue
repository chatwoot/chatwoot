<script setup>
import { ref } from 'vue';
import MultiSelect from 'dashboard/components-next/filter/inputs/MultiSelect.vue';
import { useExportLabels } from './useExportLabels';
import { DATE_FIELDS } from './selection';

defineProps({ options: { type: Object, required: true } });
const dates = defineModel('dates', { type: Object, required: true });
const choices = defineModel('choices', { type: Object, required: true });
const details = ref(null);
const { fieldLabels, dateModeLabels } = useExportLabels();
const modes = ['any', 'before', 'after', 'between'];
defineExpose({
  open: () => {
    details.value.open = true;
    details.value.querySelector('select')?.focus();
  },
});
</script>

<template>
  <details ref="details" open class="rounded-lg border border-n-weak px-4 py-3">
    <summary class="cursor-pointer font-medium text-n-slate-12">
      {{ $t('CONVERSATION_EXPORT.FILTERS') }}
    </summary>
    <div class="mt-4 flex flex-col gap-4">
      <fieldset v-for="key in DATE_FIELDS" :key="key">
        <legend class="mb-1 text-sm font-medium">
          {{ fieldLabels[key] }}
        </legend>
        <div class="flex flex-wrap items-center gap-2">
          <select
            v-model="dates[key].mode"
            :aria-label="fieldLabels[key]"
            class="mb-0 w-auto"
          >
            <option v-for="mode in modes" :key="mode" :value="mode">
              {{ dateModeLabels[mode] }}
            </option>
          </select>
          <input
            v-if="dates[key].mode !== 'any'"
            v-model="dates[key].start"
            type="date"
            class="mb-0 w-auto"
            :aria-label="$t('CONVERSATION_EXPORT.DATE')"
          />
          <input
            v-if="dates[key].mode === 'between'"
            v-model="dates[key].end"
            :min="dates[key].start"
            type="date"
            class="mb-0 w-auto"
            :aria-label="$t('CONVERSATION_EXPORT.END_DATE')"
          />
        </div>
      </fieldset>
      <div class="grid gap-4 sm:grid-cols-2">
        <fieldset v-for="(items, key) in options" :key="key" class="min-w-0">
          <legend class="mb-1 text-sm font-medium">
            {{ fieldLabels[key] }}
          </legend>
          <MultiSelect v-model="choices[key]" :options="items" />
        </fieldset>
      </div>
    </div>
  </details>
</template>
