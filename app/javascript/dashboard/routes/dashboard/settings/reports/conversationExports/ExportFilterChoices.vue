<script setup>
import { computed, ref } from 'vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';

const props = defineProps({
  label: { type: String, required: true },
  options: { type: Array, required: true },
});
const choices = defineModel({ type: Array, required: true });
const query = ref('');
const visible = ref(false);
const selected = computed(() => choices.value.map(item => item.id));
const matches = computed(() =>
  props.options.filter(item =>
    item.name
      .toLocaleLowerCase()
      .includes(query.value.trim().toLocaleLowerCase())
  )
);
const toggle = (item, checked) => {
  choices.value = checked
    ? [...choices.value, item]
    : choices.value.filter(value => value.id !== item.id);
};
</script>

<template>
  <details
    class="min-w-0 rounded-md border border-n-weak p-2"
    @toggle="visible = $event.target.open"
  >
    <summary class="cursor-pointer font-medium">
      {{
        $t('DATA_EXPORTS.CHOICE_COUNT', { field: label, count: choices.length })
      }}
    </summary>
    <div v-if="visible" class="mt-2 space-y-2">
      <input
        v-model="query"
        type="search"
        class="mb-0"
        :aria-label="$t('DATA_EXPORTS.FIND_CHOICE', { field: label })"
        :placeholder="$t('DATA_EXPORTS.FIND_CHOICE', { field: label })"
      />
      <div class="max-h-48 space-y-1 overflow-y-auto">
        <label
          v-for="item in matches"
          :key="item.id"
          class="flex items-center gap-2 rounded p-1 hover:bg-n-alpha-1"
        >
          <Checkbox
            :model-value="selected.includes(item.id)"
            @update:model-value="toggle(item, $event)"
          />
          {{ item.name }}
        </label>
        <span v-if="!matches.length" class="text-n-slate-10">{{
          $t('DATA_EXPORTS.NO_CHOICES')
        }}</span>
      </div>
    </div>
  </details>
</template>
