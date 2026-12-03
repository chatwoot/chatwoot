<script setup>
import { computed, ref } from 'vue';
import Accordion from 'dashboard/components-next/Accordion/Accordion.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Input from 'dashboard/components-next/input/Input.vue';

const props = defineProps({
  options: { type: Array, required: true },
  requiredLabel: { type: String, required: true },
});
const columns = defineModel({ type: Array, required: true });
const search = ref('');
const searchTerm = computed(() => search.value.trim().toLocaleLowerCase());
const matches = label => label.toLocaleLowerCase().includes(searchTerm.value);
const visibleOptions = computed(() => {
  const selected = columns.value.map(key =>
    props.options.find(({ value }) => value === key)
  );
  const remaining = props.options.filter(
    ({ value }) => !columns.value.includes(value)
  );
  return [...selected, ...remaining].filter(
    option => option && matches(option.label)
  );
});
function toggle(key, checked) {
  columns.value = checked
    ? [...columns.value, key]
    : columns.value.filter(value => value !== key);
}
function move(key, offset) {
  const next = [...columns.value];
  const index = next.indexOf(key);
  next.splice(index, 1);
  next.splice(index + offset, 0, key);
  columns.value = next;
}
</script>

<template>
  <Accordion
    :title="
      $t('CONVERSATION_EXPORT.SELECT_COLUMNS', { count: columns.length + 1 })
    "
  >
    <Input
      v-model="search"
      type="search"
      size="sm"
      :placeholder="$t('CONVERSATION_EXPORT.SEARCH_COLUMNS')"
      :aria-label="$t('CONVERSATION_EXPORT.SEARCH_COLUMNS')"
    />
    <ul class="m-0 mt-2 max-h-64 list-none overflow-y-auto p-0">
      <li
        v-if="matches(requiredLabel)"
        class="flex items-center gap-2 px-2 py-1.5"
      >
        <label class="m-0 flex items-center gap-2 text-sm text-n-slate-12">
          <Checkbox model-value disabled />
          {{ requiredLabel }}
        </label>
        <span class="ms-auto text-xs text-n-slate-11">{{
          $t('CONVERSATION_EXPORT.REQUIRED_COLUMN')
        }}</span>
      </li>
      <li
        v-for="option in visibleOptions"
        :key="option.value"
        class="group flex min-h-8 items-center gap-1 rounded-md px-2 hover:bg-n-alpha-2 focus-within:bg-n-alpha-2"
      >
        <label
          class="m-0 flex flex-1 cursor-pointer items-center gap-2 py-1 text-sm text-n-slate-12"
        >
          <Checkbox
            :model-value="columns.includes(option.value)"
            @update:model-value="toggle(option.value, $event)"
          />
          {{ option.label }}
        </label>
        <div
          v-if="columns.includes(option.value)"
          class="flex items-center gap-1 sm:opacity-0 sm:group-hover:opacity-100 sm:group-focus-within:opacity-100"
        >
          <Button
            ghost
            slate
            xs
            icon="i-lucide-arrow-up"
            :disabled="columns[0] === option.value"
            :aria-label="$t('DATA_EXPORTS.MOVE_UP', { column: option.label })"
            @click="move(option.value, -1)"
          />
          <Button
            ghost
            slate
            xs
            icon="i-lucide-arrow-down"
            :disabled="columns[columns.length - 1] === option.value"
            :aria-label="$t('DATA_EXPORTS.MOVE_DOWN', { column: option.label })"
            @click="move(option.value, 1)"
          />
        </div>
      </li>
    </ul>
    <p
      v-if="!visibleOptions.length && !matches(requiredLabel)"
      role="status"
      class="m-0 py-2 text-sm text-n-slate-11"
    >
      {{ $t('CONVERSATION_EXPORT.NO_MATCHING_COLUMNS') }}
    </p>
  </Accordion>
</template>
