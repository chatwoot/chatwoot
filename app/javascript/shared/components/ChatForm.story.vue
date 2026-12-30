<script setup>
import { logEvent } from '@chatwoot/showcase/client';
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import ChatForm from './ChatForm.vue';

const items = [
  { name: 'name', type: 'text', label: 'Name', placeholder: 'Your name' },
  {
    name: 'email',
    type: 'email',
    label: 'Email',
    placeholder: 'you@example.com',
  },
  {
    name: 'plan',
    type: 'select',
    label: 'Plan',
    options: [
      { label: 'Starter', value: 'starter' },
      { label: 'Pro', value: 'pro' },
    ],
  },
  {
    name: 'details',
    type: 'text_area',
    label: 'Details',
    placeholder: 'Tell us what happened',
  },
];

const variants = [
  { title: 'Form', state: { items, buttonLabel: '' } },
  {
    title: 'One field with its own button label',
    state: {
      items: [{ name: 'order', type: 'text', label: 'Order number' }],
      buttonLabel: 'Look up order',
    },
  },
];
</script>

<template>
  <Story
    title="Shared/Components/ChatForm"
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
          <ChatForm v-bind="state" @submit="logEvent('submit', $event)" />
        </div>
      </template>
    </Variant>
  </Story>
</template>
