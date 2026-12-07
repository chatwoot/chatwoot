<script setup>
import { CORNER_BOX, cornerPixels } from './pixels';

const PIXELS = cornerPixels();
</script>

<!-- The pixel cluster in a slide's top corner. Its color comes from the
     parent's text color. -->
<template>
  <svg
    :viewBox="`0 0 ${CORNER_BOX.width} ${CORNER_BOX.height}`"
    class="fill-current"
    aria-hidden="true"
  >
    <rect
      v-for="(pixel, index) in PIXELS"
      :key="index"
      :x="pixel.x"
      :y="pixel.y"
      :width="pixel.size"
      :height="pixel.size"
      rx="1.5"
      :opacity="pixel.opacity"
    />
  </svg>
</template>
