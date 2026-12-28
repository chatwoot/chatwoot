<script setup>
import { ref, computed, watch, nextTick } from 'vue';
import { vOnClickOutside } from '@vueuse/components';
import {
  useBreakpoints,
  breakpointsTailwind,
  useEventListener,
  useTimeoutFn,
} from '@vueuse/core';
import { useDropdownPosition } from 'dashboard/composables/useDropdownPosition';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';

const props = defineProps({
  align: {
    type: String,
    default: 'end',
    validator: v => ['start', 'end'].includes(v),
  },
  disableMobileView: {
    type: Boolean,
    default: false,
  },
  closeOnScroll: {
    type: Boolean,
    default: true,
  },
  showContentBorder: {
    type: Boolean,
    default: true,
  },
  openOnHover: {
    type: Boolean,
    default: false,
  },
  // For content that grows while open, so it stays on the side of the trigger it opened on.
  lockPlacement: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['show', 'hide']);

// The frame scales in from the corner nearest its trigger.
const TRANSFORM_ORIGIN_CLASSES = {
  'top-left': 'origin-top-left',
  'top-right': 'origin-top-right',
  'bottom-left': 'origin-bottom-left',
  'bottom-right': 'origin-bottom-right',
};

defineOptions({ inheritAttrs: false });

const isActive = ref(false);
// A popover opened by click stays open when the pointer leaves. Hover opens it unpinned.
const isPinned = ref(false);
// Set once the pointer rests on the content, so it can show more without a click.
const hasPointerRested = ref(false);
const triggerRef = ref(null);
const popoverRef = ref(null);
const mobileContentRef = ref(null);

const breakpoints = useBreakpoints(breakpointsTailwind);
const belowMd = breakpoints.smaller('md');
const isMobile = computed(() => !props.disableMobileView && belowMd.value);
const showPopover = computed(() => isActive.value && !isMobile.value);

const { fixedPosition, updatePosition } = useDropdownPosition(
  triggerRef,
  popoverRef,
  showPopover,
  { align: props.align, lockPlacement: props.lockPlacement }
);

const transformOriginClass = computed(() => {
  const { style } = fixedPosition.value;
  const vertical = style.bottom ? 'bottom' : 'top';
  const horizontal = style.right ? 'right' : 'left';
  return TRANSFORM_ORIGIN_CLASSES[`${vertical}-${horizontal}`];
});

const SCROLL_CLOSE_THRESHOLD = 24;
// Gives the pointer time to cross the gap between the trigger and the popover.
const HOVER_CLOSE_DELAY = 150;
// The pointer counts as resting on the content once it stays within this distance for this long.
// A pointer that only crosses the content on its way elsewhere never rests.
const REST_DELAY = 160;
const REST_TOLERANCE = 6;
const triggerTopAtOpen = ref(0);

const show = async ({ pinned = true } = {}) => {
  isPinned.value = pinned;
  isActive.value = true;
  triggerTopAtOpen.value = triggerRef.value?.getBoundingClientRect().top ?? 0;
  if (!isMobile.value) {
    await nextTick();
    updatePosition();
  }
  emit('show');
};

const hide = () => {
  if (!isActive.value) return;
  isActive.value = false;
  isPinned.value = false;
  hasPointerRested.value = false;
  emit('hide');
};

// The teleported popover tracks its trigger while ancestors scroll; allow
// small drift (trackpad inertia), but close once the trigger moves further.
useEventListener(
  window,
  'scroll',
  event => {
    if (!props.closeOnScroll || !showPopover.value) return;
    if (popoverRef.value?.contains(event.target)) return;
    const top = triggerRef.value?.getBoundingClientRect().top ?? 0;
    if (Math.abs(top - triggerTopAtOpen.value) > SCROLL_CLOSE_THRESHOLD) {
      hide();
    }
  },
  { capture: true, passive: true }
);

const toggle = async () => {
  if (isActive.value) hide();
  else await show();
};

const { start: scheduleHoverHide, stop: cancelHoverHide } = useTimeoutFn(
  hide,
  HOVER_CLOSE_DELAY,
  { immediate: false }
);

// Touch and pen keep the click behaviour, so a tap does not open and close at once.
// The mobile modal covers the trigger, so leaving the trigger would close it; it opens on click.
const isMouseHover = event =>
  props.openOnHover && !isMobile.value && event.pointerType === 'mouse';

const onPointerEnter = async event => {
  if (!isMouseHover(event)) return;
  cancelHoverHide();
  if (!isActive.value) await show({ pinned: false });
};

const onPointerLeave = event => {
  if (!isMouseHover(event) || isPinned.value) return;
  scheduleHoverHide();
};

const restAnchor = { x: 0, y: 0 };
const { start: startRestTimer, stop: stopRestTimer } = useTimeoutFn(
  () => {
    hasPointerRested.value = true;
  },
  REST_DELAY,
  { immediate: false }
);

const restartRestTimer = event => {
  restAnchor.x = event.clientX;
  restAnchor.y = event.clientY;
  startRestTimer();
};

const onContentPointerEnter = async event => {
  await onPointerEnter(event);
  if (isMouseHover(event)) restartRestTimer(event);
};

const onContentPointerMove = event => {
  if (!isMouseHover(event) || hasPointerRested.value) return;
  const distance = Math.hypot(
    event.clientX - restAnchor.x,
    event.clientY - restAnchor.y
  );
  if (distance > REST_TOLERANCE) restartRestTimer(event);
};

const onContentPointerLeave = event => {
  stopRestTimer();
  onPointerLeave(event);
};

const pin = () => {
  cancelHoverHide();
  isPinned.value = true;
};

// A click on a popover that hover opened pins it, so it does not close under the cursor.
const onTriggerClick = async () => {
  if (isActive.value && !isPinned.value) pin();
  else await toggle();
};

// Recalculate position when switching from mobile to desktop while open
watch(isMobile, async mobile => {
  if (!isActive.value || mobile) return;
  await nextTick();
  updatePosition();
});

const handleClickOutside = event => {
  if (triggerRef.value?.contains(event.target)) return;
  hide();
};

// Selectors for teleported elements that should not trigger close
const clickOutsideIgnore = [
  'dialog.ProseMirror-prompt-backdrop',
  '[data-popover-content]',
];

// An overlay opened from inside the popover teleports out of it, so its own Escape handler
// registers after this one and cannot stop it. Leave Escape to whichever overlay the key
// was pressed in; closing the popover out from under it would discard the work in progress.
const isNestedOverlay = event => {
  const overlay = event.target?.closest?.(clickOutsideIgnore.join(','));
  return Boolean(
    overlay &&
      overlay !== popoverRef.value &&
      overlay !== mobileContentRef.value
  );
};

useKeyboardEvents({
  Escape: {
    action: event => {
      if (isActive.value && !isNestedOverlay(event)) hide();
    },
    allowOnFocusedInput: true,
  },
});

defineExpose({ show, hide, toggle, pin });
</script>

<template>
  <span
    ref="triggerRef"
    v-bind="$attrs"
    class="inline-flex"
    @click="onTriggerClick"
    @pointerenter="onPointerEnter"
    @pointerleave="onPointerLeave"
  >
    <slot :is-open="isActive" :is-pinned="isPinned" />
  </span>

  <TeleportWithDirection to="body">
    <!-- Mobile: centered modal with backdrop -->
    <div
      v-if="isActive && isMobile"
      data-popover-backdrop
      class="fixed inset-0 z-[9999] flex items-start pt-[clamp(3rem,15vh,12rem)] justify-center bg-n-alpha-black1"
    >
      <div
        ref="mobileContentRef"
        v-on-click-outside="[
          handleClickOutside,
          { ignore: clickOutsideIgnore },
        ]"
        data-popover-content
        class="relative flex flex-col w-full max-w-lg max-h-[calc(100vh-4rem)] mx-4 bg-n-alpha-3 backdrop-blur-[100px] shadow-xl rounded-xl"
      >
        <div
          class="flex-1 min-h-0 overflow-y-auto overscroll-contain rounded-xl"
        >
          <slot
            name="content"
            :hide="hide"
            :pin="pin"
            :is-pinned="isPinned"
            :has-pointer-rested="hasPointerRested"
          />
        </div>
      </div>
    </div>

    <!-- Desktop: fixed popover -->
    <Transition
      enter-active-class="transition-[opacity,transform] duration-150 ease-[cubic-bezier(0.23,1,0.32,1)] motion-reduce:transition-opacity"
      enter-from-class="opacity-0 scale-[0.97] motion-reduce:scale-100"
      leave-active-class="transition-opacity duration-100 ease-out"
      leave-to-class="opacity-0"
    >
      <div
        v-if="showPopover"
        ref="popoverRef"
        v-on-click-outside="[
          handleClickOutside,
          { ignore: clickOutsideIgnore },
        ]"
        data-popover-content
        :class="[fixedPosition.class, transformOriginClass]"
        :style="fixedPosition.style"
        class="flex flex-col bg-n-alpha-3 backdrop-blur-[100px] shadow-xl rounded-xl"
        @pointerenter="onContentPointerEnter"
        @pointermove="onContentPointerMove"
        @pointerleave="onContentPointerLeave"
      >
        <div
          class="flex-1 min-h-0 overflow-y-auto overscroll-contain rounded-xl"
          :class="{ 'border border-n-strong': showContentBorder }"
        >
          <slot
            name="content"
            :hide="hide"
            :pin="pin"
            :is-pinned="isPinned"
            :has-pointer-rested="hasPointerRested"
          />
        </div>
      </div>
    </Transition>
  </TeleportWithDirection>
</template>
