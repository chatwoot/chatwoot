<script setup>
import { computed } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({ options: { type: Array, required: true } });
const columns = defineModel({ type: Array, required: true });
const labels = computed(() =>
  Object.fromEntries(props.options.map(({ value, label }) => [value, label]))
);
const available = computed(() =>
  props.options.filter(({ value }) => !columns.value.includes(value))
);
const add = event => {
  const key = event.target.value;
  if (!key) return;
  columns.value = [...columns.value, key];
  event.target.value = '';
};
const move = (index, offset) => {
  const next = [...columns.value];
  const [column] = next.splice(index, 1);
  next.splice(index + offset, 0, column);
  columns.value = next;
};
</script>

<template>
  <ol
    class="m-0 list-none divide-y divide-n-weak rounded-md border border-n-weak ps-0"
  >
    <li
      v-for="(key, index) in columns"
      :key="key"
      class="flex items-center gap-1 px-2 py-1"
    >
      <span class="me-auto">{{ labels[key] }}</span>
      <Button
        ghost
        slate
        xs
        icon="i-lucide-arrow-up"
        :disabled="index === 0"
        :aria-label="$t('DATA_EXPORTS.MOVE_UP', { column: labels[key] })"
        @click="move(index, -1)"
      />
      <Button
        ghost
        slate
        xs
        icon="i-lucide-arrow-down"
        :disabled="index === columns.length - 1"
        :aria-label="$t('DATA_EXPORTS.MOVE_DOWN', { column: labels[key] })"
        @click="move(index, 1)"
      />
      <Button
        ghost
        slate
        xs
        icon="i-lucide-x"
        :aria-label="$t('DATA_EXPORTS.REMOVE_COLUMN', { column: labels[key] })"
        @click="columns = columns.filter(value => value !== key)"
      />
    </li>
  </ol>
  <select
    v-if="available.length"
    class="mt-2 mb-0"
    :aria-label="$t('CONVERSATION_EXPORT.ADD_COLUMN')"
    @change="add"
  >
    <option value="">{{ $t('CONVERSATION_EXPORT.ADD_COLUMN') }}</option>
    <option
      v-for="option in available"
      :key="option.value"
      :value="option.value"
    >
      {{ option.label }}
    </option>
  </select>
</template>
