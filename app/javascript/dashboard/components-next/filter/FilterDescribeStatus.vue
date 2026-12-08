<script setup>
import { useI18n } from 'vue-i18n';
import { DESCRIBE_STATE } from './useFilterRecommendations';
import Button from 'next/button/Button.vue';

defineProps({
  status: { type: Object, required: true },
});

const emit = defineEmits(['stop', 'undo', 'retry']);

const { t } = useI18n();
</script>

<template>
  <p
    aria-live="polite"
    class="flex items-center gap-2 mb-0 text-sm text-n-slate-11 animate-fade-in motion-reduce:animate-none"
  >
    <template v-if="status.state === DESCRIBE_STATE.PENDING">
      <span
        class="min-w-0 bg-clip-text text-transparent bg-gradient-to-r from-n-iris-9 from-30% via-n-iris-12 to-n-iris-9 to-70% dark:from-n-slate-12 dark:from-40% dark:via-n-iris-9 dark:to-n-slate-12 dark:to-60% bg-[length:300%_100%] animate-text-shimmer motion-reduce:animate-none"
      >
        {{ t('FILTER.DESCRIBE.BUILDING', { query: status.query }) }}
      </span>
      <Button
        type="button"
        link
        blue
        sm
        class="shrink-0"
        :label="t('FILTER.DESCRIBE.STOP')"
        @click="emit('stop')"
      />
    </template>
    <template v-else-if="status.state === DESCRIBE_STATE.BUILT">
      <span class="i-lucide-check size-4 shrink-0 text-n-teal-10" />
      {{ t('FILTER.DESCRIBE.BUILT', { count: status.count }, status.count) }}
      <Button
        type="button"
        link
        blue
        sm
        class="shrink-0"
        :label="t('FILTER.DESCRIBE.UNDO')"
        @click="emit('undo')"
      />
    </template>
    <template v-else-if="status.state === DESCRIBE_STATE.EMPTY">
      {{ t('FILTER.DESCRIBE.EMPTY') }}
    </template>
    <template v-else>
      <span class="text-n-ruby-11">{{ t('FILTER.DESCRIBE.FAILED') }}</span>
      <Button
        type="button"
        link
        blue
        sm
        class="shrink-0"
        :label="t('FILTER.DESCRIBE.TRY_AGAIN')"
        @click="emit('retry')"
      />
    </template>
  </p>
</template>
