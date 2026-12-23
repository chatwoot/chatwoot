<script setup>
import { logEvent } from '@chatwoot/showcase/client';
import ChatForm from 'shared/components/ChatForm.vue';
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import VerificationCode from './VerificationCode.vue';

const box = {
  title: 'Enter the code we emailed you',
  note: 'Sent to maya.okafor@example.com. It expires in 30 minutes.',
  error: '',
  isChecking: false,
  autofocus: false,
};

const variants = [
  { title: 'Waiting for the code', state: box },
  {
    title: 'Wrong code',
    state: {
      ...box,
      error: 'That code did not match. You have 4 tries left.',
    },
  },
  { title: 'Checking the code', state: { ...box, isChecking: true } },
];

const oldCard = {
  items: [{ name: 'code', type: 'text', label: box.title }],
};
</script>

<template>
  <Story
    title="Widget/Components/Template/VerificationCode"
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
          <VerificationCode
            v-bind="state"
            @submit="logEvent('submit', $event)"
          />
        </div>
      </template>
    </Variant>
    <Variant title="Same message in the old form card" :init-state="oldCard">
      <template #default="{ state }">
        <div class="p-4 bg-n-slate-2 dark:bg-n-solid-1">
          <ChatForm v-bind="state" @submit="logEvent('submit', $event)" />
        </div>
      </template>
    </Variant>
  </Story>
</template>
