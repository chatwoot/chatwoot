<script setup>
import { ref } from 'vue';
import { useToggle } from '@vueuse/core';
import ToggleSwitch from 'dashboard/components-next/switch/Switch.vue';
import DropdownBody from './DropdownBody.vue';
import DropdownItem from './DropdownItem.vue';
import { provideDropdownContext } from './provider.js';

const [isOpen, toggle] = useToggle(true);
const lastAction = ref('Nothing clicked yet');
const isAutoOffline = ref(true);

const actions = [
  { label: 'Edit canned response', icon: 'i-lucide-pencil' },
  { label: 'Duplicate', icon: 'i-lucide-copy' },
  { label: 'Move to archive', icon: 'i-lucide-archive' },
];

provideDropdownContext({ isOpen, toggle, closeMenu: () => toggle(false) });
</script>

<template>
  <Story
    title="Components/DropdownItem"
    :layout="{ type: 'grid', width: '320px' }"
  >
    <Variant title="Label and icon">
      <div class="h-64 p-4 bg-n-background">
        <p class="mb-3 text-sm text-n-slate-11">{{ lastAction }}</p>
        <DropdownBody class="w-64">
          <DropdownItem
            v-for="action in actions"
            :key="action.label"
            :label="action.label"
            :icon="action.icon"
            :click="() => (lastAction = action.label)"
          />
        </DropdownBody>
      </div>
    </Variant>

    <Variant title="Links">
      <div class="h-40 p-4 bg-n-background">
        <DropdownBody class="w-64">
          <DropdownItem
            label="Profile settings"
            icon="i-lucide-user-pen"
            :link="{ name: 'profile_settings_index' }"
          />
          <DropdownItem
            label="Read the user guide"
            icon="i-lucide-book-open"
            link="https://docs.example.com/user-guide"
            native-link
            target="_blank"
          />
        </DropdownBody>
      </div>
    </Variant>

    <Variant title="Custom content">
      <div class="h-40 p-4 bg-n-background">
        <DropdownBody class="w-64">
          <DropdownItem preserve-open class="justify-between">
            <span>{{ $t('SIDEBAR.SET_AUTO_OFFLINE.TEXT') }}</span>
            <ToggleSwitch v-model="isAutoOffline" />
          </DropdownItem>
        </DropdownBody>
      </div>
    </Variant>
  </Story>
</template>
