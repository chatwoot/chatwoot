<script setup>
import { provideDropdownMenuContext } from './provider';

defineProps({
  placement: {
    type: String,
    default: 'top',
  },
});

const emit = defineEmits(['exitAtTop']);

const PREVIOUS = -1;
const NEXT = 1;

// Each DropdownItem registers itself when it mounts. The order of this list
// is the mount order, which differs from the DOM order after a filter changes.
const registeredItems = [];

const registerItem = item => {
  registeredItems.push(item);
};

const unregisterItem = item => {
  registeredItems.splice(registeredItems.indexOf(item), 1);
};

provideDropdownMenuContext({ registerItem, unregisterItem });

const isBefore = (element, otherElement) => {
  return Boolean(
    element.compareDocumentPosition(otherElement) &
      Node.DOCUMENT_POSITION_FOLLOWING
  );
};

const itemsInDomOrder = () => {
  return [...registeredItems].sort((item, otherItem) =>
    isBefore(item.element(), otherItem.element()) ? -1 : 1
  );
};

// Moves focus one item up or down and stops at the last item.
// ArrowUp on the first item emits exitAtTop, so a search input can take focus back.
const moveFocus = step => {
  const items = itemsInDomOrder();
  const activeIndex = items.findIndex(item =>
    item.element().contains(document.activeElement)
  );
  if (activeIndex === -1) return;

  if (activeIndex === 0 && step === PREVIOUS) {
    emit('exitAtTop');
    return;
  }

  const newIndex = Math.min(activeIndex + step, items.length - 1);
  items[newIndex].focus();
};

// A search input next to the menu calls this to move focus into the menu.
const focusFirstItem = () => {
  const [firstItem] = itemsInDomOrder();
  firstItem?.focus();
};

defineExpose({ focusFirstItem });
</script>

<template>
  <ul
    class="dropdown menu vertical"
    :class="[placement && `dropdown--${placement}`]"
    @keydown.up.prevent="moveFocus(PREVIOUS)"
    @keydown.down.prevent="moveFocus(NEXT)"
  >
    <slot />
  </ul>
</template>
