<script setup>
import { ref } from 'vue';
import { useToggle } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownFloating from './DropdownFloating.vue';
import DropdownBody from './DropdownBody.vue';
import DropdownItem from './DropdownItem.vue';
import { provideDropdownContext } from './provider.js';

const snoozeOptions = [
  'Until next reply',
  'In one hour',
  'Tomorrow morning',
  'Next week',
];

const triggerRef = ref(null);
const selectedOption = ref(snoozeOptions[0]);
const [isOpen, toggle] = useToggle(true);

const closeMenu = () => toggle(false);
const getTrigger = () => triggerRef.value?.$el ?? null;

provideDropdownContext({ isOpen, toggle, closeMenu });
</script>

<template>
  <Story
    title="Components/DropdownFloating"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant title="Menu escaping a clipped container">
      <div class="p-4 h-72 bg-n-background">
        <div class="p-3 overflow-hidden border rounded-xl border-n-weak">
          <Button
            ref="triggerRef"
            :label="`Snooze: ${selectedOption}`"
            size="sm"
            color="slate"
            @click="toggle()"
          />
          <DropdownFloating
            v-if="isOpen"
            :trigger="getTrigger"
            @escape="closeMenu"
          >
            <DropdownBody class="w-56">
              <DropdownItem
                v-for="option in snoozeOptions"
                :key="option"
                :label="option"
                icon="i-lucide-clock"
                :click="() => (selectedOption = option)"
              />
            </DropdownBody>
          </DropdownFloating>
        </div>
      </div>
    </Variant>
  </Story>
</template>
