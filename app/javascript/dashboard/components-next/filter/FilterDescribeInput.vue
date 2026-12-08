<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  DESCRIBE_QUERY_MIN_LENGTH,
  DESCRIBE_QUERY_MAX_LENGTH,
} from './helper/filterHelper';
import { DESCRIBE_STATE } from './useFilterRecommendations';
import Button from 'next/button/Button.vue';
import FilterDescribeStatus from './FilterDescribeStatus.vue';

const props = defineProps({
  placeholder: { type: String, required: true },
  status: { type: Object, default: null },
});

const emit = defineEmits(['build', 'stop', 'undo', 'retry']);

const { t } = useI18n();

const query = ref('');

watch(
  () => props.status?.query,
  statusQuery => {
    if (statusQuery) query.value = statusQuery;
  }
);

const pending = computed(() => props.status?.state === DESCRIBE_STATE.PENDING);
const couldNotBuild = computed(() =>
  [DESCRIBE_STATE.EMPTY, DESCRIBE_STATE.FAILED].includes(props.status?.state)
);
const description = computed(() => query.value.trim());
const canBuild = computed(
  () => description.value.length >= DESCRIBE_QUERY_MIN_LENGTH
);
const hasUnbuiltDescription = computed(
  () => canBuild.value && description.value !== props.status?.query
);

const onSubmit = () => {
  if (pending.value) emit('stop');
  else if (canBuild.value) emit('build', description.value);
};
</script>

<template>
  <form
    class="relative group"
    :class="{ 'animate-shake motion-reduce:animate-none': couldNotBuild }"
    @submit.prevent="onSubmit"
  >
    <span
      aria-hidden="true"
      class="absolute -inset-1 rounded-xl blur-md pointer-events-none bg-gradient-to-r from-n-iris-9 via-n-blue-9 to-n-iris-9 bg-[length:200%_100%] transition-opacity duration-500"
      :class="
        pending
          ? 'opacity-40 animate-gradient-flow motion-reduce:animate-none'
          : 'opacity-0 group-focus-within:opacity-20'
      "
    />
    <div
      class="relative p-px rounded-lg bg-gradient-to-r bg-[length:200%_100%]"
      :class="
        pending
          ? 'from-n-iris-9 via-n-blue-9 to-n-iris-9 animate-gradient-flow motion-reduce:animate-none'
          : 'from-n-iris-6 via-n-blue-6 to-n-iris-6 focus-within:from-n-iris-8 focus-within:via-n-blue-8 focus-within:to-n-iris-8'
      "
    >
      <div
        class="flex items-center gap-2 h-10 ps-3 pe-2 rounded-[0.4375rem] bg-n-solid-1"
      >
        <span
          class="i-ph-sparkle-fill size-4 shrink-0 text-n-iris-9"
          :class="{ 'animate-twinkle motion-reduce:animate-none': pending }"
        />
        <input
          v-model="query"
          :maxlength="DESCRIBE_QUERY_MAX_LENGTH"
          :placeholder="placeholder"
          :aria-label="placeholder"
          :readonly="pending"
          class="reset-base flex-1 min-w-0 h-full !mb-0 bg-transparent border-0 outline-none text-body-main text-n-slate-12 placeholder:text-n-slate-10 text-ellipsis"
          @keydown.esc="pending && emit('stop')"
        />
        <FilterDescribeStatus
          v-if="status && !pending"
          :status="status"
          class="shrink-0 whitespace-nowrap me-2"
          @undo="emit('undo')"
          @retry="emit('retry')"
        />
        <Button
          v-if="pending"
          type="submit"
          xs
          faded
          slate
          icon="i-lucide-square"
          class="shrink-0"
          :label="t('FILTER.DESCRIBE.STOP')"
        />
        <Button
          v-else-if="hasUnbuiltDescription"
          type="submit"
          xs
          solid
          blue
          trailing-icon
          icon="i-lucide-corner-down-left"
          class="shrink-0 animate-fade-in motion-reduce:animate-none"
          :label="t('FILTER.DESCRIBE.BUILD')"
        />
      </div>
    </div>
  </form>
</template>
