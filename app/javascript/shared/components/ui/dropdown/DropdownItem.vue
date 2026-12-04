<script setup>
import { onBeforeUnmount, onMounted, ref } from 'vue';
import { useDropdownMenuContext } from './provider';

defineProps({
  disabled: {
    type: Boolean,
    default: false,
  },
});

const { registerItem, unregisterItem } = useDropdownMenuContext();

const itemRef = ref(null);

// The item's slot holds one focusable element, such as a button.
const item = {
  element: () => itemRef.value,
  focus: () => itemRef.value.firstElementChild.focus(),
};

onMounted(() => registerItem(item));
onBeforeUnmount(() => unregisterItem(item));
</script>

<template>
  <li
    ref="itemRef"
    class="mb-1 list-none dropdown-menu__item"
    :class="{
      'is-disabled': disabled,
    }"
    :tabindex="disabled ? null : -1"
    :aria-disabled="disabled"
  >
    <slot />
  </li>
</template>

<style lang="scss" scoped>
.dropdown-menu__item {
  :deep(a),
  :deep(.button) {
    @apply inline-flex whitespace-nowrap w-full text-left rtl:text-right;
  }
}

// A hacky fix to remove the background that came from the foundation styles node module file
// Can be removed once we remove the foundation styles node module
.dropdown.menu {
  // Top-level item
  > li > a {
    background: transparent;
    padding: 4px 10.8px;
  }
}
</style>
