<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import YearInReviewAPI from 'dashboard/api/yearInReview';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { useMapGetter } from 'dashboard/composables/store';
import { useTrack } from 'dashboard/composables';
import { YEAR_IN_REVIEW_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import CaptainCharacter from './CaptainCharacter.vue';
import PixelCorner from './PixelCorner.vue';
import SpeechBubble from './SpeechBubble.vue';
import RemarkBubble from './RemarkBubble.vue';
import SummaryTiles from './SummaryTiles.vue';
import ShareCard from './ShareCard.vue';
import ShareModal from './ShareModal.vue';
import { buildSlides } from './slides';

const props = defineProps({
  show: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['close']);

const { t, locale } = useI18n();
const currentUser = useMapGetter('getCurrentUser');

const yearData = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const currentIndex = ref(0);
const showShareModal = ref(false);
const shareCardRef = ref(null);

const userName = computed(() => {
  const { available_name: availableName, name } = currentUser.value || {};
  return (availableName || name || '').split(' ')[0];
});

const slides = computed(() => {
  if (!yearData.value) return [];
  return buildSlides(yearData.value, {
    t,
    locale: locale.value,
    userName: userName.value,
  });
});

const slide = computed(() => slides.value[currentIndex.value]);
const summarySlide = computed(() => slides.value.at(-1));
const isFirstSlide = computed(() => currentIndex.value === 0);
const isLastSlide = computed(
  () => currentIndex.value === slides.value.length - 1
);
const isSummary = computed(() => slide.value?.key === 'summary');
const hasSummaryStats = computed(
  () =>
    Boolean(summarySlide.value?.highlight) ||
    summarySlide.value?.tiles.length > 0
);

const fetchYearInReview = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    const { data } = await YearInReviewAPI.get({ timezone });
    yearData.value = data;
  } catch {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const open = () => {
  useTrack(YEAR_IN_REVIEW_EVENTS.MODAL_OPENED);
  currentIndex.value = 0;
  fetchYearInReview();
};

const close = () => {
  showShareModal.value = false;
  yearData.value = null;
  emit('close');
};

const goToSlide = index => {
  currentIndex.value = Math.min(Math.max(index, 0), slides.value.length - 1);
};

const nextSlide = () => {
  if (isLastSlide.value) return;
  useTrack(YEAR_IN_REVIEW_EVENTS.NEXT_CLICKED);
  goToSlide(currentIndex.value + 1);
};

const previousSlide = () => {
  goToSlide(currentIndex.value - 1);
};

const openShareModal = () => {
  useTrack(YEAR_IN_REVIEW_EVENTS.SHARE_CLICKED);
  showShareModal.value = true;
};

const whenOpen = action => () => {
  if (props.show && !showShareModal.value) action();
};

useKeyboardEvents({
  Escape: { action: whenOpen(close) },
  ArrowLeft: { action: whenOpen(previousSlide) },
  ArrowRight: { action: whenOpen(nextSlide) },
});

watch(
  () => props.show,
  isShown => {
    if (isShown) open();
  },
  { immediate: true }
);
</script>

<template>
  <Teleport to="body">
    <!-- A plain page with the year in a centered card. The progress, share
         and close controls run along the top edge and Previous / Next along
         the bottom; the card is 16:9 on wide screens and fills the space
         between on narrow ones. The space between the controls scrolls on
         short screens. -->
    <div
      v-if="show"
      class="fixed inset-0 z-[9999] flex overflow-hidden font-inter text-n-slate-12 bg-n-solid-1"
      role="dialog"
      aria-modal="true"
      :aria-label="t('YEAR_IN_REVIEW.TITLE', { year: yearData?.year || '' })"
    >
      <div
        class="flex flex-col w-full h-full gap-3 p-3 md:gap-6 md:px-8 md:py-6"
      >
        <header
          v-if="slide"
          class="flex items-center flex-shrink-0 w-full gap-3 md:gap-5"
        >
          <div class="flex flex-1 gap-1 md:gap-1.5">
            <button
              v-for="(item, index) in slides"
              :key="item.key"
              type="button"
              class="flex-1 px-0 py-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
              :aria-label="
                t('YEAR_IN_REVIEW.NAVIGATION.GO_TO_SLIDE', {
                  number: index + 1,
                })
              "
              :aria-current="index === currentIndex ? 'step' : undefined"
              @click="goToSlide(index)"
            >
              <span
                class="block h-0.5 rounded-full transition-colors"
                :class="
                  index <= currentIndex ? 'bg-n-slate-12' : 'bg-n-slate-12/15'
                "
              />
            </button>
          </div>
          <button
            type="button"
            class="flex items-center justify-center rounded-full size-10 bg-n-slate-2 hover:bg-n-slate-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
            :aria-label="t('YEAR_IN_REVIEW.NAVIGATION.SHARE')"
            @click="openShareModal"
          >
            <i class="i-lucide-share size-5" />
          </button>
          <button
            type="button"
            class="flex items-center justify-center rounded-full size-10 bg-n-slate-2 hover:bg-n-slate-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
            :aria-label="t('YEAR_IN_REVIEW.CLOSE')"
            @click="close"
          >
            <i class="i-lucide-x size-5" />
          </button>
        </header>

        <div class="flex flex-col flex-1 min-h-0 overflow-y-auto">
          <div
            class="relative grid flex-1 flex-shrink-0 overflow-clip transition-colors duration-500 border-2 rounded-3xl md:flex-none md:m-auto md:w-full md:max-w-5xl"
            :class="
              slide
                ? [slide.theme.page, slide.theme.edge]
                : 'bg-n-violet-3 border-n-violet-5'
            "
          >
            <PixelCorner
              class="absolute top-0 transition-colors duration-500 end-0 w-48 h-32 md:w-80 md:h-52 rtl:-scale-x-100"
              :class="slide ? slide.theme.pixels : 'text-n-violet-6'"
            />
            <!-- Holds the card at 16:9 on wide screens; a slide that needs
                 more room makes the card taller. -->
            <div
              class="hidden col-start-1 row-start-1 md:block aspect-video"
              aria-hidden="true"
            />
            <div class="relative flex flex-col col-start-1 row-start-1">
              <div
                v-if="!slide"
                class="relative flex flex-col items-center justify-center flex-1 gap-4 px-6 text-center"
              >
                <span
                  v-if="!hasError"
                  class="inline-block border-4 rounded-full size-10 border-n-violet-11 border-t-transparent animate-spin"
                />
                <p class="max-w-md text-xl font-420">
                  {{
                    hasError
                      ? t('YEAR_IN_REVIEW.ERROR')
                      : t('YEAR_IN_REVIEW.LOADING')
                  }}
                </p>
                <button
                  type="button"
                  class="px-5 text-base rounded-full h-11 font-640 bg-n-solid-1 hover:bg-n-solid-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
                  @click="close"
                >
                  {{ t('YEAR_IN_REVIEW.CLOSE') }}
                </button>
              </div>

              <main v-else class="relative flex flex-1">
                <Transition
                  mode="out-in"
                  enter-active-class="transition duration-300 ease-out motion-reduce:transition-none"
                  enter-from-class="opacity-0 translate-y-3"
                  leave-active-class="transition duration-150 ease-in motion-reduce:transition-none"
                  leave-to-class="opacity-0"
                >
                  <!-- Wide screens: Captain stands beside the bubble and the
                 remark. Narrow screens: the bubble on top, then Captain
                 beside the remark. -->
                  <div
                    :key="slide.key"
                    class="flex flex-col justify-center w-full gap-8 px-4 py-6 m-auto md:flex-row md:items-end md:px-16 md:pt-6"
                    :class="
                      isSummary ? 'md:gap-8 md:pb-2' : 'md:gap-9 md:pb-10'
                    "
                  >
                    <CaptainCharacter
                      :pose="slide.character.pose"
                      :prop="slide.character.prop"
                      class="flex-shrink-0 hidden md:block"
                      :class="isSummary ? 'w-48' : 'w-72'"
                    />
                    <div
                      class="flex flex-col items-start min-w-0 gap-3"
                      :class="
                        isSummary ? 'w-full md:max-w-lg md:gap-2.5' : 'md:gap-4'
                      "
                    >
                      <SpeechBubble
                        :slide="slide"
                        :summary="isSummary"
                        class="z-10"
                      >
                        <SummaryTiles
                          v-if="isSummary && hasSummaryStats"
                          :highlight="slide.highlight"
                          :tiles="slide.tiles"
                        />
                      </SpeechBubble>
                      <div class="flex items-end gap-1.5 ps-3 md:ps-0">
                        <CaptainCharacter
                          :pose="slide.character.pose"
                          :prop="slide.character.prop"
                          class="flex-shrink-0 md:hidden"
                          :class="isSummary ? 'w-28' : 'w-36'"
                        />
                        <RemarkBubble v-if="slide.remark">
                          {{ slide.remark }}
                        </RemarkBubble>
                      </div>
                    </div>
                  </div>
                </Transition>
              </main>
            </div>
          </div>
        </div>
        <footer
          v-if="slide"
          class="flex items-center justify-between flex-shrink-0 w-full gap-3"
        >
          <button
            type="button"
            class="flex items-center gap-1 text-base rounded-full h-11 ps-3 pe-4 font-640 bg-n-slate-2 hover:bg-n-slate-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
            :class="{ invisible: isFirstSlide }"
            @click="previousSlide"
          >
            <i class="i-lucide-chevron-left size-5 rtl:rotate-180" />
            {{ t('YEAR_IN_REVIEW.NAVIGATION.PREVIOUS') }}
          </button>
          <button
            v-if="isLastSlide"
            type="button"
            class="flex items-center gap-2 px-5 text-base rounded-full h-11 font-640 bg-n-slate-12 text-n-solid-1 hover:opacity-90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-slate-12"
            @click="openShareModal"
          >
            <i class="i-lucide-share size-5" />
            {{ t('YEAR_IN_REVIEW.SUMMARY.SHARE_CTA') }}
          </button>
          <button
            v-else
            type="button"
            class="flex items-center gap-1 text-base rounded-full h-11 ps-5 pe-3.5 font-640 bg-n-slate-12 text-n-solid-1 hover:opacity-90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-slate-12"
            @click="nextSlide"
          >
            {{ t('YEAR_IN_REVIEW.NAVIGATION.NEXT') }}
            <i class="i-lucide-chevron-right size-5 rtl:rotate-180" />
          </button>
        </footer>

        <ShareCard
          v-if="slide"
          ref="shareCardRef"
          :summary="summarySlide"
          :user-name="userName"
        />
      </div>
    </div>

    <ShareModal
      v-if="showShareModal"
      :target="shareCardRef"
      :year="yearData.year"
      @close="showShareModal = false"
    />
  </Teleport>
</template>
