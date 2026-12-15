<script setup>
import { computed, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FilterSelect from 'dashboard/components-next/filter/inputs/FilterSelect.vue';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';

const props = defineProps({
  options: { type: Array, default: () => [] },
  placeholder: { type: String, default: '' },
  hasError: { type: Boolean, default: false },
  ariaLabel: { type: String, required: true },
  disabled: { type: Boolean, default: false },
});

const selected = defineModel({ type: String, default: '' });
const triggerRef = ref(null);
const selectedLabel = computed(
  () =>
    props.options.find(option => option.value === selected.value)?.label ||
    props.placeholder
);

// Onboarding cards clip overflow, so use the shared floating menu support.
provideDropdownTeleport();
</script>

<template>
  <FilterSelect
    v-model="selected"
    :options="options"
    class="min-w-0"
    @update:model-value="triggerRef?.$el.focus()"
  >
    <template #trigger="{ toggle, isOpen }">
      <Button
        ref="triggerRef"
        type="button"
        slate
        ghost
        sm
        no-animation
        class="w-full min-w-0 !h-auto !justify-end !gap-1 !p-0 !rounded-none !bg-transparent !font-normal"
        :class="{ 'animate-shake': hasError }"
        :aria-label="`${ariaLabel}: ${selectedLabel}`"
        :aria-expanded="isOpen"
        :disabled="disabled"
        @click="toggle"
      >
        <span
          class="min-w-0 truncate"
          :class="selected ? 'text-n-slate-12' : 'text-n-slate-9'"
        >
          {{ selectedLabel }}
        </span>
        <Icon
          :icon="isOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          class="size-4 shrink-0 text-n-slate-9"
        />
      </Button>
    </template>
  </FilterSelect>
</template>
