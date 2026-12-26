<script setup>
import DateInput from 'dashboard/components/ui/DatePicker/DateInput.vue';

defineProps({ context: { type: Object, required: true } });
</script>

<template>
  <DateInput
    :id="context.id"
    :model-value="context._value"
    :class="context.classes.input"
    @update:model-value="context.node.input($event)"
    @blur="context.handlers.blur"
  />
</template>
