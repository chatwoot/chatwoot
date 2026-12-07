<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useBranding } from 'shared/composables/useBranding';
import CaptainCharacter from './CaptainCharacter.vue';
import PixelCorner from './PixelCorner.vue';
import { CAPTAIN_POSES } from './slides';

const props = defineProps({
  // The summary slide from buildSlides.
  summary: {
    type: Object,
    required: true,
  },
  userName: {
    type: String,
    default: '',
  },
});

const LOGO_SRC = '/brand-assets/logo.svg';

const { t } = useI18n();
const { replaceInstallationName } = useBranding();

const lead = computed(() =>
  replaceInstallationName(
    props.userName
      ? t('YEAR_IN_REVIEW.SHARE_CARD.LEAD', { name: props.userName })
      : t('YEAR_IN_REVIEW.SHARE_CARD.LEAD_WITHOUT_NAME')
  )
);
const thanks = computed(() =>
  t('YEAR_IN_REVIEW.SHARE_CARD.THANKS', { nextYear: props.summary.year + 1 })
);
</script>

<!-- The 4:5 image of the year, kept off screen and rendered to a PNG when
     sharing: the year in Captain's speech bubble with four stats, and Captain
     celebrating below. -->
<template>
  <div
    class="fixed top-0 flex flex-col overflow-hidden pointer-events-none start-full p-10 bg-n-violet-3 text-n-slate-12 font-inter"
    aria-hidden="true"
  >
    <PixelCorner
      class="absolute top-0 end-0 w-72 h-48 text-n-violet-6 rtl:-scale-x-100"
    />
    <header class="relative flex items-center justify-between">
      <img :src="LOGO_SRC" alt="" class="h-6" />
      <span class="text-sm tracking-tight font-640 text-n-violet-11">
        {{ t('YEAR_IN_REVIEW.SHARE_CARD.TAG', { year: summary.year }) }}
      </span>
    </header>

    <div
      class="relative z-10 p-7 mt-6 border-2 rounded-3xl bg-n-solid-1 border-n-violet-5 shadow-lg shadow-n-violet-6"
    >
      <p
        class="m-0 text-xl leading-tight tracking-tight font-420 text-n-slate-11"
      >
        {{ lead }}
      </p>
      <p
        class="m-0 mt-1.5 text-8xl font-640 leading-none tracking-tighter -ms-1"
      >
        {{ summary.giant }}
      </p>
      <ul class="grid grid-cols-2 gap-2 p-0 m-0 mt-5 list-none">
        <li
          v-for="(tile, index) in summary.shareTiles"
          :key="tile.key"
          class="flex flex-col gap-3 p-4 rounded-2xl"
          :class="index === 0 ? 'bg-n-violet-4' : 'bg-n-slate-2'"
        >
          <span
            class="grid rounded-lg place-items-center size-8"
            :class="index === 0 ? 'bg-n-solid-1 text-n-violet-11' : tile.chip"
          >
            <i :class="tile.icon" class="size-5" />
          </span>
          <div>
            <p class="m-0 text-4xl leading-none tracking-tight font-640">
              {{ tile.value }}
            </p>
            <p class="m-0 mt-1 text-sm leading-snug font-420 text-n-slate-11">
              {{ tile.label }}
            </p>
          </div>
        </li>
      </ul>
      <svg
        class="absolute overflow-visible start-20 top-full -mt-0.5 size-7 fill-n-solid-1 stroke-n-violet-5 rtl:-scale-x-100"
        viewBox="0 0 30 30"
        aria-hidden="true"
      >
        <path d="M0 0 C10 8 22 16 30 30 C28 19 27 9 26 0 Z" stroke="none" />
        <path
          d="M2 2 C11 9 22 17 30 30 C28 19 26 10 24 2"
          fill="none"
          stroke-width="1.5"
          stroke-linejoin="round"
        />
      </svg>
    </div>

    <div class="relative flex items-end flex-1 gap-4 ps-5">
      <CaptainCharacter
        :pose="CAPTAIN_POSES.CELEBRATE"
        class="flex-shrink-0 w-40"
      />
      <p
        class="px-4 py-3 m-0 mb-9 text-lg leading-snug tracking-tight rounded-2xl rounded-es-md bg-n-solid-1 font-420 whitespace-pre-line"
      >
        {{ thanks }}
      </p>
    </div>
  </div>
</template>
