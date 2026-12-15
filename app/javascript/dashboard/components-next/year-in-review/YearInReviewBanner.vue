<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useMapGetter } from 'dashboard/composables/store';
import { useBranding } from 'shared/composables/useBranding';
import YearInReviewModal from './YearInReviewModal.vue';
import CaptainCharacter from './CaptainCharacter.vue';
import PixelCorner from './PixelCorner.vue';
import { REVIEW_YEAR, CAPTAIN_POSES } from './slides';
import { useYearInReview } from './useYearInReview';

const { t } = useI18n();
const { replaceInstallationName } = useBranding();
const { uiSettings, updateUISettings } = useUISettings();
const accountId = useMapGetter('getCurrentAccountId');
const { isAvailable } = useYearInReview();
const showModal = ref(false);

const dismissedKey = computed(
  () => `yir_closed_${accountId.value}_${REVIEW_YEAR}`
);
const isDismissed = computed(
  () => uiSettings.value?.[dismissedKey.value] === true
);

const dismiss = () => {
  updateUISettings({ [dismissedKey.value]: true });
};
</script>

<template>
  <div class="w-full">
    <!-- Wrapped's own look: soft violet, the pixel corner and Captain waving. -->
    <div
      v-if="isAvailable && !isDismissed"
      class="relative flex flex-col gap-3 p-3 mx-2 mb-1 overflow-hidden border rounded-2xl rounded-es-md bg-n-violet-3 border-n-violet-5 font-inter text-n-slate-12"
    >
      <PixelCorner
        class="absolute top-0 w-32 h-20 end-0 text-n-violet-6 rtl:-scale-x-100"
      />
      <div class="relative flex items-start gap-2">
        <CaptainCharacter
          :pose="CAPTAIN_POSES.WAVE"
          class="flex-shrink-0 w-12 -ms-1 -mt-1"
        />
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <p class="m-0 text-sm leading-tight tracking-tight font-640">
            {{ t('YEAR_IN_REVIEW.BANNER.TITLE', { year: REVIEW_YEAR }) }}
          </p>
          <p class="m-0 text-xs leading-snug font-420 text-n-slate-11">
            {{
              replaceInstallationName(t('YEAR_IN_REVIEW.BANNER.DESCRIPTION'))
            }}
          </p>
        </div>
        <button
          type="button"
          class="flex items-center justify-center flex-shrink-0 p-0 rounded-full size-6 bg-n-solid-1/75 text-n-slate-12 hover:bg-n-solid-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
          :aria-label="t('YEAR_IN_REVIEW.BANNER.DISMISS')"
          @click="dismiss"
        >
          <i class="flex-shrink-0 i-lucide-x size-3.5" />
        </button>
      </div>
      <button
        type="button"
        class="relative w-full px-3 py-2 text-xs rounded-full font-640 bg-n-slate-12 text-n-solid-1 hover:opacity-90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-slate-12"
        @click="showModal = true"
      >
        {{ t('YEAR_IN_REVIEW.BANNER.BUTTON', { year: REVIEW_YEAR }) }}
      </button>
    </div>

    <YearInReviewModal :show="showModal" @close="showModal = false" />
  </div>
</template>
