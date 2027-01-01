<script setup>
import { onMounted, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownContainer from './DropdownContainer.vue';
import DropdownBody from './DropdownBody.vue';
import DropdownSection from './DropdownSection.vue';
import DropdownItem from './DropdownItem.vue';
import DropdownSeparator from './DropdownSeparator.vue';

const triggerRef = ref(null);

const assignmentActions = [
  { label: 'Assign to me', icon: 'i-lucide-user-plus' },
  { label: 'Add a label', icon: 'i-lucide-tag' },
  { label: 'Mute conversation', icon: 'i-lucide-bell-off' },
];

const doNothing = () => {};

onMounted(() => triggerRef.value.$el.click());
</script>

<template>
  <Story
    title="Components/DropdownContainer"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant title="Menu with trigger">
      <div class="p-4 h-80 bg-n-background">
        <DropdownContainer>
          <template #trigger="{ isOpen, toggle }">
            <Button
              ref="triggerRef"
              label="Conversation actions"
              size="sm"
              color="slate"
              trailing-icon
              :icon="isOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
              @click="toggle"
            />
          </template>
          <DropdownBody class="w-64">
            <DropdownSection title="Assignment">
              <DropdownItem
                v-for="action in assignmentActions"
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
        </DropdownContainer>
      </div>
    </Variant>
  </Story>
</template>
