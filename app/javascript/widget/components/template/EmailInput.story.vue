<script setup>
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import EmailInput from './EmailInput.vue';

const prompt = 'Get notified by email';
const state = { messageContentAttributes: {} };
</script>

<template>
  <Story
    title="Widget/Components/Template/EmailInput"
    :layout="{ type: 'grid', width: 320 }"
  >
    <WidgetStory />
    <Variant title="Asking for an email" :init-state="state">
      <template #default="{ state: email }">
        <div class="p-4 bg-n-slate-2 dark:bg-n-solid-1">
          <div
            class="chat-bubble agent bg-n-background dark:bg-n-solid-3 text-n-slate-12"
          >
            {{ prompt }}
            <EmailInput :message-id="1" v-bind="email" />
          </div>
        </div>
      </template>
    </Variant>
  </Story>
</template>
