<script setup>
import { computed, ref } from 'vue';
import { vOnClickOutside } from '@vueuse/components';
import Draggable from 'vuedraggable';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import DropdownBody from 'dashboard/components-next/dropdown-menu/base/DropdownBody.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Label from 'dashboard/components-next/label/Label.vue';

const props = defineProps({
  options: { type: Array, required: true },
  requiredLabel: { type: String, required: true },
});
const columns = defineModel({ type: Array, required: true });

const trigger = ref(null);
const scroller = ref(null);
const isOpen = ref(false);
const search = ref('');

const matches = label =>
  label.toLocaleLowerCase().includes(search.value.trim().toLocaleLowerCase());
const selectedOptions = computed(() =>
  columns.value
    .map(key => props.options.find(({ value }) => value === key))
    .filter(option => option && matches(option.label))
);
const remainingOptions = computed(() =>
  props.options.filter(
    ({ value, label }) => !columns.value.includes(value) && matches(label)
  )
);

const closeMenu = () => {
  isOpen.value = false;
  search.value = '';
};
const onEscape = event => {
  if (!isOpen.value) return;
  event.stopPropagation();
  closeMenu();
  trigger.value.$el.focus();
};
const toggleColumn = (key, checked) => {
  columns.value = checked
    ? [...columns.value, key]
    : columns.value.filter(value => value !== key);
};
const moveColumn = (key, index) => {
  const next = columns.value.filter(value => value !== key);
  next.splice(index, 0, key);
  columns.value = next;
};
const reorderColumns = options => {
  columns.value = options.map(({ value }) => value);
};
</script>

<template>
  <div v-on-click-outside="closeMenu" class="relative" @keydown.esc="onEscape">
    <Button
      ref="trigger"
      sm
      faded
      slate
      trailing-icon
      icon="i-lucide-chevron-down"
      :label="
        $t('CONVERSATION_EXPORT.SELECT_COLUMNS', { count: columns.length + 1 })
      "
      :aria-expanded="isOpen"
      @click="isOpen = !isOpen"
    />
    <DropdownBody
      v-if="isOpen"
      tabindex="-1"
      class="z-50 mt-1 outline-none top-full start-0 w-80 sm:start-auto sm:end-0"
      strong
    >
      <Input
        v-model="search"
        type="search"
        size="sm"
        autofocus
        :placeholder="$t('CONVERSATION_EXPORT.SEARCH_COLUMNS')"
        :aria-label="$t('CONVERSATION_EXPORT.SEARCH_COLUMNS')"
      />
      <div ref="scroller" class="overflow-y-auto max-h-96">
        <div
          v-if="matches(requiredLabel)"
          class="flex items-center gap-2 px-2 min-h-8"
        >
          <Icon icon="i-lucide-lock" class="size-3.5 text-n-slate-10" />
          <label
            class="flex items-center flex-1 gap-2 m-0 text-body-main text-n-slate-12"
          >
            <Checkbox model-value disabled class="shrink-0" />
            {{ requiredLabel }}
          </label>
          <Label :label="$t('CONVERSATION_EXPORT.REQUIRED_COLUMN')" compact />
        </div>
        <Draggable
          :model-value="selectedOptions"
          item-key="value"
          tag="ul"
          class="p-0 m-0 list-none"
          ghost-class="opacity-40"
          :scroll="scroller"
          :disabled="Boolean(search.trim())"
          @update:model-value="reorderColumns"
        >
          <template #item="{ element: option }">
            <li
              class="flex items-center gap-2 px-2 rounded-md group min-h-8 hover:bg-n-alpha-2 focus-within:bg-n-alpha-2"
            >
              <Icon
                icon="i-lucide-grip-vertical"
                class="size-3.5 text-n-slate-10 cursor-grab"
              />
              <label
                class="flex items-center flex-1 gap-2 py-1 m-0 cursor-pointer text-body-main text-n-slate-12"
              >
                <Checkbox
                  model-value
                  class="shrink-0"
                  @update:model-value="toggleColumn(option.value, $event)"
                />
                {{ option.label }}
              </label>
              <div
                class="flex items-center gap-1 sm:opacity-0 sm:group-hover:opacity-100 sm:group-focus-within:opacity-100"
              >
                <Button
                  ghost
                  slate
                  xs
                  icon="i-lucide-arrow-up"
                  :disabled="columns[0] === option.value"
                  :aria-label="
                    $t('DATA_EXPORTS.MOVE_UP', { column: option.label })
                  "
                  @click="
                    moveColumn(option.value, columns.indexOf(option.value) - 1)
                  "
                />
                <Button
                  ghost
                  slate
                  xs
                  icon="i-lucide-arrow-down"
                  :disabled="columns[columns.length - 1] === option.value"
                  :aria-label="
                    $t('DATA_EXPORTS.MOVE_DOWN', { column: option.label })
                  "
                  @click="
                    moveColumn(option.value, columns.indexOf(option.value) + 1)
                  "
                />
              </div>
            </li>
          </template>
        </Draggable>
        <ul class="p-0 m-0 list-none">
          <li
            v-for="option in remainingOptions"
            :key="option.value"
            class="flex items-center gap-2 px-2 rounded-md min-h-8 hover:bg-n-alpha-2 focus-within:bg-n-alpha-2"
          >
            <span class="size-3.5" />
            <label
              class="flex items-center flex-1 gap-2 py-1 m-0 cursor-pointer text-body-main text-n-slate-11"
            >
              <Checkbox
                :model-value="false"
                class="shrink-0"
                @update:model-value="toggleColumn(option.value, $event)"
              />
              {{ option.label }}
            </label>
          </li>
        </ul>
      </div>
      <p
        v-if="
          !matches(requiredLabel) &&
          !selectedOptions.length &&
          !remainingOptions.length
        "
        role="status"
        class="px-2 m-0 text-body-main text-n-slate-11"
      >
        {{ $t('CONVERSATION_EXPORT.NO_MATCHING_COLUMNS') }}
      </p>
    </DropdownBody>
  </div>
</template>
