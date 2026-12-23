<script setup>
import { ref } from 'vue';
import DropdownMenu from './DropdownMenu.vue';
import Button from 'dashboard/components-next/button/Button.vue';
const menuItems = [
  { label: 'Edit', action: 'edit', icon: 'i-lucide-pencil' },
  { label: 'Publish', action: 'publish', icon: 'i-lucide-check' },
  { label: 'Archive', action: 'archive', icon: 'i-lucide-archive' },
  { label: 'Delete', action: 'delete', icon: 'i-lucide-trash' },
];
const isOpen = ref(false);
const toggleDropdown = () => {
  isOpen.value = !isOpen.value;
};
const handleAction = () => {
  isOpen.value = false;
};
</script>

<template>
  <Story title="Components/DropdownMenu" :layout="{ type: 'grid', width: 300 }">
    <Variant title="Default">
      <div class="p-4 bg-n-background h-72">
        <div class="relative">
          <Button label="Open Menu" size="sm" @click="toggleDropdown" />
          <DropdownMenu
            v-if="isOpen"
            :menu-items="menuItems"
            class="absolute left-0 top-10"
            @action="handleAction"
          />
        </div>
      </div>
    </Variant>

    <Variant title="Always Open">
      <div class="p-4 bg-n-background h-72">
        <DropdownMenu :menu-items="menuItems" @action="handleAction" />
      </div>
    </Variant>

    <Variant title="Custom Items">
      <div class="p-4 bg-n-background h-72">
        <DropdownMenu
          :menu-items="[
            { label: 'Custom 1', action: 'custom1', icon: 'i-lucide-file-up' },
            { label: 'Custom 2', action: 'custom2', icon: 'i-lucide-file' },
            { label: 'Danger', action: 'delete', icon: 'i-lucide-trash' },
          ]"
          @action="handleAction"
        />
      </div>
    </Variant>

    <Variant title="With search">
      <div class="p-4 bg-n-background h-72">
        <DropdownMenu
          :menu-items="[
            { label: 'Custom 1', action: 'custom1', icon: 'i-lucide-file-up' },
            { label: 'Custom 2', action: 'custom2', icon: 'i-lucide-file' },
            { label: 'Danger', action: 'delete', icon: 'i-lucide-trash' },
          ]"
          show-search
          @action="handleAction"
        />
      </div>
    </Variant>
  </Story>
</template>
