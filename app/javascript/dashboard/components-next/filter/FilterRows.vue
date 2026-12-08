<script setup>
import { computed, nextTick, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { refAutoReset, usePreferredReducedMotion } from '@vueuse/core';
import { DESCRIBE_STATE } from './useFilterRecommendations';

const props = defineProps({
  status: { type: Object, default: null },
});

const { t } = useI18n();
const reducedMotion = usePreferredReducedMotion();
const container = useTemplateRef('container');
const landing = refAutoReset(false, 1000);

const describing = computed(
  () => props.status?.state === DESCRIBE_STATE.PENDING
);

watch(
  () => props.status?.state,
  async state => {
    landing.value = state === DESCRIBE_STATE.BUILT;
    if (reducedMotion.value === 'reduce') return;
    const heightBefore = container.value.offsetHeight;
    await nextTick();
    const heightAfter = container.value.offsetHeight;
    if (heightAfter === heightBefore) return;
    container.value.animate(
      { height: [`${heightBefore}px`, `${heightAfter}px`] },
      { duration: 550, easing: 'cubic-bezier(0.32, 0.72, 0, 1)' }
    );
  }
);

const LANDING_CLASSES = [
  '[mask-image:linear-gradient(90deg,#000_45%,transparent_55%)]',
  '[mask-size:250%_100%]',
  '[mask-clip:no-clip]',
  'animate-wipe',
  'rtl:[mask-image:linear-gradient(270deg,#000_45%,transparent_55%)]',
  'rtl:[mask-position:100%_0]',
  'rtl:animate-wipe-rtl',
  'motion-reduce:animate-none',
];

const rowClass = index => {
  if (!props.status?.rows?.includes(index)) return '';
  if (describing.value) return 'opacity-40 blur-[0.125rem]';
  return landing.value ? LANDING_CLASSES : '';
};
</script>

<template>
  <div ref="container" class="relative">
    <span
      aria-hidden="true"
      class="absolute inset-0 rounded-2xl blur-xl pointer-events-none bg-gradient-to-r from-n-iris-9 via-n-blue-9 to-n-iris-9 bg-[length:200%_100%] transition-opacity"
      :class="
        describing
          ? 'opacity-25 duration-500 animate-gradient-flow motion-reduce:animate-none'
          : 'opacity-0 duration-700 ease-linear'
      "
    />
    <span v-if="describing" role="status" class="sr-only">
      {{ t('FILTER.DESCRIBE.BUILDING', { query: status.query }) }}
    </span>
    <ul
      class="relative grid gap-4 list-none min-w-0 [&>li]:transition-[opacity,filter] [&>li]:duration-300 [&>li]:ease-[cubic-bezier(0.32,0.72,0,1)]"
      :inert="describing"
    >
      <slot :row-class="rowClass" />
    </ul>
  </div>
</template>
