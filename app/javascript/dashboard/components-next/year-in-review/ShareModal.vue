<script setup>
import { ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { toPng } from 'html-to-image';
import interVariable from 'shared/assets/fonts/Inter/InterVariable.woff2?url';

const props = defineProps({
  target: {
    type: Object,
    default: null,
  },
  year: {
    type: Number,
    required: true,
  },
});

const emit = defineEmits(['close']);

const { t } = useI18n();

// The card is drawn at 576 x 720 CSS pixels and exported at 1080 x 1350.
const CARD_WIDTH = 576;
const CARD_HEIGHT = 720;
const IMAGE_PIXEL_RATIO = 1.875;

const isGenerating = ref(true);
const hasFailed = ref(false);
const imageUrl = ref(null);

const fileName = `chatwoot-${props.year}-wrapped.png`;

const toDataUrl = async url => {
  const blob = await (await fetch(url)).blob();
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = reject;
    reader.readAsDataURL(blob);
  });
};

// html-to-image can't read the app's cross-origin stylesheets, so embed the
// Inter variable font the card uses. Without it the type would render in a
// fallback font with different widths.
const buildFontEmbedCSS = async () => {
  const dataUrl = await toDataUrl(interVariable);
  return `@font-face { font-family: 'Inter'; font-weight: 100 900; src: url(${dataUrl}) format('woff2'); }`;
};

const element = () => props.target?.$el || props.target;

const downloadImage = () => {
  const link = document.createElement('a');
  link.href = imageUrl.value;
  link.download = fileName;
  link.click();
};

const shareImage = async () => {
  const blob = await (await fetch(imageUrl.value)).blob();
  const file = new File([blob], fileName, { type: 'image/png' });

  if (!navigator.canShare?.({ files: [file] })) {
    downloadImage();
    return;
  }

  try {
    await navigator.share({
      title: t('YEAR_IN_REVIEW.SHARE_MODAL.SHARE_TITLE', { year: props.year }),
      text: t('YEAR_IN_REVIEW.SHARE_MODAL.SHARE_TEXT', { year: props.year }),
      files: [file],
    });
  } catch {
    // The user dismissed the share sheet; nothing to do.
  }
};

onMounted(async () => {
  // The card is parked off screen, where it would shrink to fit. Give it the
  // image's size while it's captured: the export reads each part's live layout.
  const card = element();
  card.style.width = `${CARD_WIDTH}px`;
  card.style.height = `${CARD_HEIGHT}px`;
  try {
    imageUrl.value = await toPng(card, {
      width: CARD_WIDTH,
      height: CARD_HEIGHT,
      pixelRatio: IMAGE_PIXEL_RATIO,
      fontEmbedCSS: await buildFontEmbedCSS(),
      // The card is parked off screen; draw the copy at the image's origin.
      style: {
        position: 'static',
        insetInlineStart: 'auto',
        width: `${CARD_WIDTH}px`,
        height: `${CARD_HEIGHT}px`,
      },
    });
  } catch {
    hasFailed.value = true;
  } finally {
    card.style.width = '';
    card.style.height = '';
    isGenerating.value = false;
  }
});
</script>

<template>
  <div
    class="fixed inset-0 z-[10001] flex items-center justify-center p-4 bg-modal-backdrop-dark font-inter"
    role="dialog"
    aria-modal="true"
    :aria-label="t('YEAR_IN_REVIEW.SHARE_MODAL.TITLE')"
    @click.self="emit('close')"
  >
    <div
      class="flex flex-col w-full max-w-md gap-5 p-5 bg-n-solid-1 rounded-3xl text-n-slate-12"
    >
      <div class="flex items-center justify-between">
        <h3 class="text-xl tracking-tight font-640">
          {{ t('YEAR_IN_REVIEW.SHARE_MODAL.TITLE') }}
        </h3>
        <button
          type="button"
          class="flex items-center justify-center rounded-full size-9 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
          :aria-label="t('YEAR_IN_REVIEW.CLOSE')"
          @click="emit('close')"
        >
          <i class="i-lucide-x size-5" />
        </button>
      </div>

      <div
        v-if="isGenerating"
        class="flex flex-col items-center justify-center gap-3 h-96"
      >
        <span
          class="inline-block border-4 rounded-full size-10 border-n-violet-4 border-t-n-violet-11 animate-spin"
        />
        <p class="text-sm">{{ t('YEAR_IN_REVIEW.SHARE_MODAL.PREPARING') }}</p>
      </div>

      <p v-else-if="hasFailed" class="py-16 text-center">
        {{ t('YEAR_IN_REVIEW.SHARE_MODAL.FAILED') }}
      </p>

      <template v-else>
        <img
          :src="imageUrl"
          :alt="t('YEAR_IN_REVIEW.SHARE_MODAL.SHARE_TITLE', { year })"
          class="w-full h-auto shadow-sm rounded-2xl ring-1 ring-n-weak"
        />
        <div class="flex gap-3">
          <button
            type="button"
            class="flex items-center justify-center flex-1 gap-2 px-4 text-base rounded-full h-11 font-640 bg-n-slate-12 text-n-solid-1 hover:opacity-90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-slate-12"
            @click="downloadImage"
          >
            <i class="i-lucide-download size-5" />
            {{ t('YEAR_IN_REVIEW.SHARE_MODAL.DOWNLOAD') }}
          </button>
          <button
            type="button"
            class="flex items-center justify-center gap-2 px-5 text-base rounded-full h-11 font-640 bg-n-alpha-2 hover:bg-n-alpha-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-slate-12"
            @click="shareImage"
          >
            <i class="i-lucide-share size-5" />
            {{ t('YEAR_IN_REVIEW.SHARE_MODAL.SHARE') }}
          </button>
        </div>
      </template>
    </div>
  </div>
</template>
