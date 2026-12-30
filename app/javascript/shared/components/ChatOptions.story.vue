<script setup>
import { logEvent } from '@chatwoot/showcase/client';
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import ChatOptions from './ChatOptions.vue';

const question = {
  title: 'Which plan are you asking about?',
  options: [
    { id: 'starter', title: 'Starter', value: 'starter' },
    { id: 'pro', title: 'Pro', value: 'pro' },
    { id: 'enterprise', title: 'Enterprise', value: 'enterprise' },
  ],
  hideFields: false,
};

const variants = [
  { title: 'Waiting for an answer', state: question },
  { title: 'Answered', state: { ...question, hideFields: true } },
];
</script>

<template>
  <Story
    title="Shared/Components/ChatOptions"
    :layout="{ type: 'grid', width: 320 }"
  >
    <WidgetStory />
    <Variant
      v-for="variant in variants"
      :key="variant.title"
      :title="variant.title"
      :init-state="variant.state"
    >
      <template #default="{ state }">
        <div class="p-4 bg-n-slate-2 dark:bg-n-solid-1">
          <ChatOptions
            v-bind="state"
            @option-select="logEvent('optionSelect', $event)"
          />
        </div>
      </template>
    </Variant>
  </Story>
</template>
