<script setup>
import { computed, ref, watch } from 'vue';
import Draggable from 'vuedraggable';
import { useUISettings } from 'dashboard/composables/useUISettings';

import Button from 'dashboard/components-next/button/Button.vue';
import AttributeRow from './AttributeRow.vue';
import PanelSection from './PanelSection.vue';
import { orderBySaved, withHiddenStaticKeys } from './helpers';
import { useScrollBackOnFold } from './useScrollBackOnFold';

const props = defineProps({
  title: { type: String, required: true },
  definitions: { type: Array, required: true },
  staticRows: { type: Array, default: () => [] },
  values: { type: Object, required: true },
  orderKey: { type: String, required: true },
  showUnusedKey: { type: String, required: true },
});

const emit = defineEmits(['update', 'delete']);

const { uiSettings, updateUISettings } = useUISettings();

const savedOrder = computed(() => uiSettings.value[props.orderKey] ?? []);
const showUnused = computed(() => !!uiSettings.value[props.showUnusedKey]);

const ordered = computed(() =>
  orderBySaved(
    [
      ...props.staticRows,
      ...props.definitions.map(definition => ({
        ...definition,
        value: props.values[definition.attributeKey] ?? '',
      })),
    ],
    savedOrder.value,
    attribute => attribute.attributeKey
  )
);

const isUsed = attribute =>
  attribute.static || attribute.attributeKey in props.values;

const used = computed(() => ordered.value.filter(isUsed));
const unusedCount = computed(() => ordered.value.length - used.value.length);

const canReorder = computed(() => showUnused.value || !unusedCount.value);

const visible = computed(() => (showUnused.value ? ordered.value : used.value));

const rows = ref([]);
watch(
  visible,
  visibleRows => {
    rows.value = [...visibleRows];
  },
  { immediate: true }
);

const saveOrder = () => {
  const visibleOrder = rows.value.map(attribute => attribute.attributeKey);
  updateUISettings({
    [props.orderKey]: withHiddenStaticKeys(savedOrder.value, visibleOrder),
  });
};

const toggleUnused = () => {
  updateUISettings({ [props.showUnusedKey]: !showUnused.value });
};

const listTopRef = useScrollBackOnFold(showUnused);
</script>

<template>
  <PanelSection :title="title" :count="used.length || null">
    <div ref="listTopRef" class="scroll-mt-20" />
    <Draggable
      v-model="rows"
      item-key="attributeKey"
      handle=".attribute-handle"
      ghost-class="opacity-40"
      animation="150"
      :disabled="!canReorder"
      class="flex flex-col"
      @end="saveOrder"
    >
      <template #item="{ element }">
        <AttributeRow
          :attribute="element"
          :is-editing-view="isUsed(element)"
          :draggable="canReorder"
          @update="emit('update', element.attributeKey, $event)"
          @delete="emit('delete', element.attributeKey)"
        />
      </template>
    </Draggable>
    <p v-if="!rows.length" class="py-1 mb-0 text-sm text-n-slate-10">
      {{ $t('CONVERSATION_SIDEBAR.PANEL.NOTHING_SET') }}
    </p>
    <Button
      v-if="unusedCount"
      link
      slate
      xs
      :icon="showUnused ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
      class="mt-1"
      :label="
        showUnused
          ? $t('CONVERSATION_SIDEBAR.PANEL.SHOW_LESS')
          : $t('CONVERSATION_SIDEBAR.PANEL.EMPTY_COUNT', {
              count: unusedCount,
            })
      "
      @click="toggleUnused"
    />
  </PanelSection>
</template>
