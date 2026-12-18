<script setup>
import { computed } from 'vue';
import { getContrastingTextColor } from '@chatwoot/utils';
import { useMapGetter } from 'dashboard/composables/store';
import CustomButton from 'shared/components/Button.vue';

const props = defineProps({
  message: { type: String, default: '' },
  options: { type: Array, default: () => [] },
});

const emit = defineEmits(['optionSelect']);

const widgetColor = useMapGetter('appConfig/getWidgetColor');

const textColor = computed(() => getContrastingTextColor(widgetColor.value));
const primaryOption = computed(() => props.options[0]);
const otherOptions = computed(() => props.options.slice(1));
</script>

<template>
  <div
    class="!flex flex-col gap-3 w-full !max-w-sm !p-4 chat-bubble agent bg-n-background dark:bg-n-solid-3 text-n-slate-12"
  >
    <span class="text-sm text-n-slate-12">{{ message }}</span>
    <div class="flex flex-col gap-2">
      <CustomButton
        block
        class="text-sm font-medium"
        :bg-color="widgetColor"
        :text-color="textColor"
        @click="emit('optionSelect', primaryOption)"
      >
        {{ primaryOption.title }}
      </CustomButton>
      <button
        v-for="option in otherOptions"
        :key="option.value"
        type="button"
        class="px-4 py-3 w-full text-sm font-medium leading-4 bg-transparent rounded-lg border-0 dark:bg-n-alpha-2 outline outline-1 -outline-offset-1 cursor-pointer outline-n-weak text-n-slate-12 hover:bg-n-alpha-2"
        @click="emit('optionSelect', option)"
      >
        {{ option.title }}
      </button>
    </div>
  </div>
</template>
