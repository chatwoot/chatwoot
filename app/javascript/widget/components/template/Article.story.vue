<script setup>
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import ChatArticle from './Article.vue';

const state = {
  items: [
    {
      title: 'How refunds work',
      description: 'Refunds go back to the payment method you used.',
      link: 'https://example.com/help/refunds',
    },
    {
      title: 'Change your billing email',
      description: 'Update the address your receipts are sent to.',
      link: 'https://example.com/help/billing-email',
    },
  ],
};
</script>

<template>
  <Story
    title="Widget/Components/Template/Article"
    :layout="{ type: 'grid', width: 320 }"
  >
    <WidgetStory />
    <Variant title="Two articles" :init-state="state">
      <template #default="{ state: articles }">
        <div class="p-4 bg-n-slate-2 dark:bg-n-solid-1">
          <ChatArticle v-bind="articles" />
        </div>
      </template>
    </Variant>
  </Story>
</template>
