<script setup>
import { computed } from 'vue';
import { usePreferredReducedMotion } from '@vueuse/core';
import { CAPTAIN_POSES, CAPTAIN_PROPS } from './slides';
import { CAPTAIN_HEAD_PATHS, CAPTAIN_COLORS } from './captainArt';
import { confettiPixels } from './pixels';

const props = defineProps({
  pose: {
    type: String,
    required: true,
    validator: value => Object.values(CAPTAIN_POSES).includes(value),
  },
  // What Captain holds up in the HOLD pose.
  prop: {
    type: String,
    default: '',
    validator: value =>
      value === '' || Object.values(CAPTAIN_PROPS).includes(value),
  },
});

// Captain's head is the Captain icon, scaled into the character's body.
const HEAD_TRANSFORM = 'translate(33.1 56.8) scale(.2406)';
const ARM_WIDTH = 12;
const HAND_RADIUS = 9;
const ARMS = {
  leftDown: { path: 'M42 128 Q24 138 27 157', hand: [27, 159] },
  leftUp: { path: 'M42 122 Q20 110 22 86', hand: [22, 83] },
  rightUp: { path: 'M158 122 Q180 110 178 86', hand: [178, 83] },
};

const C = CAPTAIN_COLORS;
// Confetti tones, picked per pixel by confettiPixels().
const CONFETTI_TONES = [
  'text-n-violet-7',
  'text-n-violet-6',
  'text-n-violet-8',
  'text-n-violet-7',
  'text-n-amber-7',
];
// One layer per tone: the image export keeps colors set on a root <svg>, not
// on its children.
const CONFETTI_LAYERS = CONFETTI_TONES.map((tone, index) => ({
  tone,
  pixels: confettiPixels().filter(pixel => pixel.tone === index),
}));
// Every pose moves the same way: a slow bob and a sway of the raised arm,
// carrying its prop, on one shared beat.
const MOTION_DURATION = '2.6s';
const ARM_SWAY = '-6 160 122;10 160 122;-6 160 122';

const reducedMotion = usePreferredReducedMotion();
const isAnimated = computed(() => reducedMotion.value !== 'reduce');
const isCelebrating = computed(() => props.pose === CAPTAIN_POSES.CELEBRATE);
const isHolding = computed(() => props.pose === CAPTAIN_POSES.HOLD);
const leftArm = computed(() =>
  isCelebrating.value ? ARMS.leftUp : ARMS.leftDown
);
</script>

<!-- Captain, the character who tells the year: a body made of the Captain
     icon, with arms, feet and, per pose, a wave, a prop or a party hat. When
     celebrating, confetti spills past the drawing around Captain. -->
<template>
  <div class="relative" aria-hidden="true">
    <template v-if="isCelebrating">
      <svg
        v-for="layer in CONFETTI_LAYERS"
        :key="layer.tone"
        viewBox="0 0 240 220"
        class="absolute inset-0 overflow-visible fill-current"
        :class="layer.tone"
      >
        <rect
          v-for="(pixel, index) in layer.pixels"
          :key="index"
          :x="pixel.x"
          :y="pixel.y"
          :width="pixel.size"
          :height="pixel.size"
          rx="2"
          :opacity="pixel.opacity"
        />
      </svg>
    </template>
    <svg viewBox="0 0 240 220" class="relative block w-full h-auto">
      <g transform="translate(20 20)">
        <ellipse cx="100" cy="191" rx="50" ry="7" :fill="C.ink" opacity=".14" />
        <g>
          <animateTransform
            v-if="isAnimated"
            attributeName="transform"
            type="translate"
            values="0 0;0 -4;0 0"
            :dur="MOTION_DURATION"
            repeatCount="indefinite"
          />

          <g v-if="isCelebrating" :stroke="C.ink" stroke-width="3">
            <rect
              x="2"
              y="44"
              width="8"
              height="17"
              rx="3"
              :fill="C.yellow"
              transform="rotate(-24 6 52)"
            />
            <circle cx="40" cy="14" r="5.5" :fill="C.blue" />
            <rect
              x="148"
              y="2"
              width="8"
              height="16"
              rx="3"
              :fill="C.red"
              transform="rotate(18 152 10)"
            />
            <rect
              x="186"
              y="34"
              width="8"
              height="16"
              rx="3"
              :fill="C.green"
              transform="rotate(32 190 42)"
            />
            <circle cx="200" cy="112" r="5" :fill="C.yellow" />
            <circle cx="-4" cy="104" r="4.5" :fill="C.red" />
          </g>

          <ellipse cx="78" cy="181" rx="15" ry="9" :fill="C.ink" />
          <ellipse cx="122" cy="181" rx="15" ry="9" :fill="C.ink" />

          <path
            :d="leftArm.path"
            fill="none"
            :stroke="C.ink"
            :stroke-width="ARM_WIDTH"
            stroke-linecap="round"
          />
          <circle
            :cx="leftArm.hand[0]"
            :cy="leftArm.hand[1]"
            :r="HAND_RADIUS"
            :fill="C.ink"
          />
          <g>
            <animateTransform
              v-if="isAnimated"
              attributeName="transform"
              type="rotate"
              :values="ARM_SWAY"
              :dur="MOTION_DURATION"
              repeatCount="indefinite"
            />
            <path
              :d="ARMS.rightUp.path"
              fill="none"
              :stroke="C.ink"
              :stroke-width="ARM_WIDTH"
              stroke-linecap="round"
            />
            <circle
              :cx="ARMS.rightUp.hand[0]"
              :cy="ARMS.rightUp.hand[1]"
              :r="HAND_RADIUS"
              :fill="C.ink"
            />
          </g>

          <g :transform="HEAD_TRANSFORM">
            <path :d="CAPTAIN_HEAD_PATHS.outer" :fill="C.white" />
            <path
              :d="CAPTAIN_HEAD_PATHS.ring"
              :fill="C.ink"
              fill-rule="evenodd"
            />
            <template v-if="!isCelebrating">
              <path :d="CAPTAIN_HEAD_PATHS.leftEye" :fill="C.ink" />
              <path :d="CAPTAIN_HEAD_PATHS.rightEye" :fill="C.ink" />
            </template>
          </g>

          <template v-if="isCelebrating">
            <g
              fill="none"
              :stroke="C.ink"
              stroke-width="5.5"
              stroke-linecap="round"
            >
              <path d="M69 117 Q74.7 107 80.5 117" />
              <path d="M86.3 117 Q92 107 97.7 117" />
            </g>
            <path
              d="M77 127 Q83.5 138 90 127 Z"
              :fill="C.ink"
              :stroke="C.ink"
              stroke-width="3"
              stroke-linejoin="round"
            />
            <path
              d="M78 74 L102 18 L124 72 Z"
              :fill="C.yellow"
              :stroke="C.ink"
              stroke-width="6"
              stroke-linejoin="round"
            />
            <path
              d="M88 52 L113 46"
              :stroke="C.ink"
              stroke-width="4"
              stroke-linecap="round"
            />
            <circle
              cx="102"
              cy="16"
              r="9"
              :fill="C.red"
              :stroke="C.ink"
              stroke-width="5"
            />
          </template>

          <!-- The prop sways with the raised arm that holds it. -->
          <g v-if="isHolding">
            <animateTransform
              v-if="isAnimated"
              attributeName="transform"
              type="rotate"
              :values="ARM_SWAY"
              :dur="MOTION_DURATION"
              repeatCount="indefinite"
            />
            <g
              transform="translate(148 20) rotate(8 30 28)"
              :stroke="C.ink"
              stroke-width="4.5"
              stroke-linejoin="round"
              stroke-linecap="round"
            >
              <template v-if="prop === CAPTAIN_PROPS.CONVERSATIONS">
                <rect
                  x="2"
                  y="2"
                  width="38"
                  height="27"
                  rx="10"
                  :fill="C.blue"
                />
                <path d="M10 28 L7 38 L19 29" :fill="C.blue" />
                <rect
                  x="20"
                  y="20"
                  width="38"
                  height="27"
                  rx="10"
                  :fill="C.white"
                />
                <path d="M48 46 L52 55 L40 47" :fill="C.white" />
                <g :fill="C.ink" stroke="none">
                  <circle cx="30" cy="33.5" r="2.6" />
                  <circle cx="39" cy="33.5" r="2.6" />
                  <circle cx="48" cy="33.5" r="2.6" />
                </g>
              </template>
              <template v-else-if="prop === CAPTAIN_PROPS.REPLIES">
                <path d="M5 27 L57 5 L43 51 L30 36 Z" :fill="C.white" />
                <path d="M57 5 L30 36" fill="none" />
                <path d="M30 36 L28 49 L37 41" :fill="C.lilac" />
                <path d="M2 44 H12 M8 53 H18" fill="none" />
              </template>
              <template v-else-if="prop === CAPTAIN_PROPS.NOTES">
                <path d="M7 5 H53 V37 L37 53 H7 Z" :fill="C.yellow" />
                <path d="M37 53 V37 H53" :fill="C.white" />
                <path d="M15 18 H45 M15 28 H35" fill="none" />
              </template>
              <template v-else-if="prop === CAPTAIN_PROPS.RESOLVED">
                <circle cx="30" cy="28" r="25" :fill="C.green" />
                <path
                  d="M18 28 L26 36 L42 19"
                  fill="none"
                  :stroke="C.white"
                  stroke-width="6.5"
                />
              </template>
              <template v-else-if="prop === CAPTAIN_PROPS.DAY">
                <rect
                  x="5"
                  y="9"
                  width="50"
                  height="44"
                  rx="9"
                  :fill="C.white"
                />
                <path
                  d="M5 23 V18 A9 9 0 0 1 14 9 H46 A9 9 0 0 1 55 18 V23 Z"
                  :fill="C.red"
                />
                <path d="M17 3 V14 M43 3 V14" fill="none" stroke-width="5" />
                <g :fill="C.ink" stroke="none">
                  <circle cx="18" cy="33" r="2.6" />
                  <circle cx="30" cy="33" r="2.6" />
                  <circle cx="42" cy="33" r="2.6" />
                  <circle cx="18" cy="44" r="2.6" />
                  <circle cx="30" cy="44" r="2.6" />
                </g>
                <circle
                  cx="42"
                  cy="44"
                  r="6"
                  :fill="C.yellow"
                  stroke-width="3.5"
                />
              </template>
              <template v-else-if="prop === CAPTAIN_PROPS.REPLY_TIME">
                <rect x="24" y="1" width="12" height="8" rx="3" :fill="C.ink" />
                <path d="M48 12 L53 7" fill="none" />
                <circle cx="30" cy="32" r="22" :fill="C.white" />
                <path
                  d="M30 32 V18 M30 32 L39 37"
                  fill="none"
                  stroke-width="5"
                />
                <circle cx="30" cy="32" r="3" :fill="C.ink" stroke="none" />
              </template>
              <template v-else-if="prop === CAPTAIN_PROPS.RATING">
                <path
                  d="M30 3 L37.1 20.3 L55.7 21.7 L41.4 33.7 L45.9 51.8 L30 42 L14.1 51.8 L18.6 33.7 L4.3 21.7 L22.9 20.3 Z"
                  :fill="C.yellow"
                />
                <g :fill="C.ink" stroke="none">
                  <circle cx="25" cy="29" r="2.4" />
                  <circle cx="35" cy="29" r="2.4" />
                </g>
                <path d="M26 35 Q30 38.5 34 35" fill="none" stroke-width="3" />
              </template>
            </g>
          </g>
        </g>
      </g>
    </svg>
  </div>
</template>
