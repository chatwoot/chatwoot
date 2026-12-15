<script setup>
import { ref } from 'vue';
import LabelItem from './LabelItem.vue';

const billingLabel = { id: 1, title: 'billing-question', color: '#2781F6' };

const labels = ref([
  billingLabel,
  { id: 2, title: 'priority-customer', color: '#F1A256' },
  { id: 3, title: 'refund-requested', color: '#E5484D' },
]);

const hoveredLabelId = ref(null);

const removeLabel = label => {
  labels.value = labels.value.filter(item => item.id !== label.id);
};
</script>

<template>
  <Story
    title="Components/Label/LabelItem"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant title="Default">
      <div class="flex p-4 bg-n-background">
        <LabelItem :label="billingLabel" />
      </div>
    </Variant>

    <Variant title="Hovered">
      <div class="flex p-4 bg-n-background">
        <LabelItem :label="billingLabel" is-hovered />
      </div>
    </Variant>

    <Variant title="Hover to remove">
      <div
        class="flex flex-wrap items-center gap-2 p-4 bg-n-background"
        @mouseleave="hoveredLabelId = null"
      >
        <LabelItem
          v-for="label in labels"
          :key="label.id"
          :label="label"
          :is-hovered="hoveredLabelId === label.id"
          @hover="hoveredLabelId = $event"
          @remove="removeLabel"
        />
      </div>
    </Variant>
  </Story>
</template>
