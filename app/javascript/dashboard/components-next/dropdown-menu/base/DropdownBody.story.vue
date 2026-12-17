<script setup>
import { useToggle } from '@vueuse/core';
import DropdownBody from './DropdownBody.vue';
import DropdownSection from './DropdownSection.vue';
import DropdownItem from './DropdownItem.vue';
import DropdownSeparator from './DropdownSeparator.vue';
import { provideDropdownContext } from './provider.js';

const [isOpen, toggle] = useToggle(true);

const statusActions = [
  { label: 'Mark as resolved', icon: 'i-lucide-check' },
  { label: 'Snooze until tomorrow', icon: 'i-lucide-alarm-clock' },
  { label: 'Mark as pending', icon: 'i-lucide-hourglass' },
];

const teams = ['Billing support', 'Onboarding', 'Technical escalations'];

const doNothing = () => {};

provideDropdownContext({ isOpen, toggle, closeMenu: doNothing });
</script>

<template>
  <Story
    title="Components/DropdownBody"
    :layout="{ type: 'grid', width: '360px' }"
  >
    <Variant title="Sections and items">
      <div class="relative p-4 h-72 bg-n-background">
        <DropdownBody class="w-64">
          <DropdownSection title="Status">
            <DropdownItem
              v-for="action in statusActions"
              :key="action.label"
              :label="action.label"
              :icon="action.icon"
              :click="doNothing"
            />
          </DropdownSection>
          <DropdownSeparator />
          <DropdownItem
            label="Delete conversation"
            icon="i-lucide-trash"
            :click="doNothing"
          />
        </DropdownBody>
      </div>
    </Variant>

    <Variant title="Strong border (stacked menus)">
      <div class="relative p-4 h-56 bg-n-background">
        <DropdownBody strong class="w-64">
          <DropdownSection title="Assign team">
            <DropdownItem
              v-for="team in teams"
              :key="team"
              :label="team"
              icon="i-lucide-users"
              :click="doNothing"
            />
          </DropdownSection>
        </DropdownBody>
      </div>
    </Variant>
  </Story>
</template>
