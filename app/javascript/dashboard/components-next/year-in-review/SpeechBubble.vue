<script setup>
defineProps({
  slide: {
    type: Object,
    required: true,
  },
  // The summary bubble is wider, with a smaller year and the stat tiles.
  summary: {
    type: Boolean,
    default: false,
  },
});
</script>

<!-- Captain's speech bubble: the lead-in, the number, and its unit in the
     slide's color. Its tail points left at Captain on wide screens and down
     at Captain on narrow ones. -->
<template>
  <div
    class="relative border-2 bg-n-solid-1 rounded-3xl shadow-lg transition-colors duration-500"
    :class="[
      slide.theme.edge,
      slide.theme.shadow,
      summary
        ? 'w-full p-4 md:px-6 md:py-5'
        : 'w-fit min-w-64 max-w-full px-6 pt-5 pb-6 md:px-12 md:pt-9 md:pb-10 md:min-w-96 md:max-w-2xl',
    ]"
  >
    <p
      class="m-0 text-xl leading-tight tracking-tight font-420 text-n-slate-11 text-balance md:text-3xl"
    >
      {{ slide.lead }}
    </p>
    <p
      class="m-0 font-640 leading-none tracking-tighter whitespace-nowrap text-n-slate-12"
      :class="
        summary
          ? 'mt-1.5 text-5xl -ms-0.5 md:mt-2 md:text-6xl md:-ms-1'
          : 'mt-2 text-7xl -ms-1 md:mt-3.5 md:text-9xl md:-ms-1.5'
      "
    >
      {{ slide.giant }}
    </p>
    <p
      v-if="slide.unit"
      class="flex items-center gap-2 m-0 mt-3 text-xl font-640 leading-tight tracking-tight md:gap-3 md:mt-4 md:text-3xl"
      :class="slide.theme.accent"
    >
      <svg
        viewBox="0 0 10 10"
        class="flex-shrink-0 fill-current size-2.5 md:size-3.5"
        aria-hidden="true"
      >
        <rect width="4.4" height="4.4" />
        <rect x="5.6" width="4.4" height="4.4" opacity=".35" />
        <rect y="5.6" width="4.4" height="4.4" opacity=".35" />
        <rect x="5.6" y="5.6" width="4.4" height="4.4" />
      </svg>
      {{ slide.unit }}
    </p>
    <slot />

    <!-- The tails share the bubble's border: the fill covers the seam and the
         stroke runs only along the two curves. -->
    <svg
      class="absolute hidden md:block overflow-visible end-full -me-0.5 bottom-11 w-8 h-9 fill-n-solid-1 rtl:-scale-x-100"
      :class="slide.theme.tail"
      viewBox="0 0 31 34"
      aria-hidden="true"
    >
      <path d="M31 0 C24 10 14 22 0 32 C12 32 22 30 31 26 Z" stroke="none" />
      <path
        d="M29 2 C23 11 13 22 0 32 C12 32 21 30 29 27"
        fill="none"
        stroke-width="2"
        stroke-linejoin="round"
      />
    </svg>
    <svg
      class="absolute md:hidden overflow-visible start-10 top-full -mt-0.5 size-8 fill-n-solid-1 rtl:-scale-x-100"
      :class="slide.theme.tail"
      viewBox="0 0 30 30"
      aria-hidden="true"
    >
      <path d="M0 0 C10 8 22 16 30 30 C28 19 27 9 26 0 Z" stroke="none" />
      <path
        d="M2 2 C11 9 22 17 30 30 C28 19 26 10 24 2"
        fill="none"
        stroke-width="2"
        stroke-linejoin="round"
      />
    </svg>
  </div>
</template>
