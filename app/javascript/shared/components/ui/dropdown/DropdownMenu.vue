<script setup>
import { ref } from 'vue';

defineProps({
  placement: {
    type: String,
    default: 'top',
  },
});

const emit = defineEmits(['exitAtTop']);

const MENU_BUTTON_SELECTOR = 'li.dropdown-menu__item > button';
const PREVIOUS = -1;
const NEXT = 1;

const dropdownMenuRef = ref(null);

const menuButtons = () => {
  return Array.from(
    dropdownMenuRef.value.querySelectorAll(MENU_BUTTON_SELECTOR)
  );
};

// Moves focus one item up or down and stops at the last item.
// ArrowUp on the first item emits exitAtTop, so a search input can take focus back.
const moveFocus = step => {
  const buttons = menuButtons();
  const activeIndex = buttons.indexOf(document.activeElement);
  if (activeIndex === -1) return;

  if (activeIndex === 0 && step === PREVIOUS) {
    emit('exitAtTop');
    return;
  }

  const newIndex = Math.min(activeIndex + step, buttons.length - 1);
  buttons[newIndex].focus();
};

// A search input next to the menu calls this to move focus into the menu.
const focusFirstItem = () => {
  const [firstButton] = menuButtons();
  firstButton?.focus();
};

defineExpose({ focusFirstItem });
</script>

<template>
  <ul
    ref="dropdownMenuRef"
    class="dropdown menu vertical"
    :class="[placement && `dropdown--${placement}`]"
    @keydown.up.prevent="moveFocus(PREVIOUS)"
    @keydown.down.prevent="moveFocus(NEXT)"
  >
    <slot />
  </ul>
</template>
