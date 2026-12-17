<script setup>
import { computed } from 'vue';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';

const props = defineProps({
  content: {
    type: String,
    required: true,
  },
});

const { formatMessage } = useMessageFormatter();

const formattedContent = computed(() => formatMessage(props.content, false));
</script>

<template>
  <div
    class="rounded-xl shadow-sm border border-n-weak bg-n-solid-2 py-4 space-y-3"
  >
    <h3
      class="px-4 text-xs font-medium tracking-wider uppercase text-n-slate-10"
    >
      {{ $t('BILLING_SETTINGS.HELP.TITLE') }}
    </h3>
    <div
      v-dompurify-html="formattedContent"
      class="px-4 text-sm text-n-slate-11 [&>*+*]:mt-2 [&_ul]:list-disc [&_ul]:ps-5 [&_li+li]:mt-1 [&_a]:text-n-blue-11 [&_a]:underline [&_strong]:font-medium [&_strong]:text-n-slate-12"
    />
  </div>
</template>
