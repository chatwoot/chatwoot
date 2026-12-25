<script setup>
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import ChatCard from './ChatCard.vue';

const card = {
  title: 'Pro plan',
  description: 'Unlimited agents, automations and reports.',
  mediaUrl: '/assets/images/dashboard/captain/assistant-light.svg',
  actions: [
    { type: 'link', text: 'See pricing', uri: 'https://example.com/pricing' },
    { type: 'postback', text: 'Talk to sales', payload: 'TALK_TO_SALES' },
  ],
};
</script>

<template>
  <Story
    title="Shared/Components/ChatCard"
    :layout="{ type: 'grid', width: 320 }"
  >
    <WidgetStory />
    <Variant title="Card with a link and a postback" :init-state="card">
      <template #default="{ state }">
        <div class="p-4 bg-n-slate-2 dark:bg-n-solid-1">
          <ChatCard v-bind="state" />
        </div>
      </template>
    </Variant>
  </Story>
</template>
