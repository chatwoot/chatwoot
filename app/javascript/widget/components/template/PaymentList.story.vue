<script setup>
import { logEvent } from '@chatwoot/showcase/client';
import ChatOptions from 'shared/components/ChatOptions.vue';
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import PaymentList from './PaymentList.vue';

const payments = [
  {
    title: '29.00 USD, paid on December 16, 2026, Pro plan, monthly',
    value: 'pro-plan',
    amount: '29.00 USD',
    date: 'December 16, 2026',
    description: 'Pro plan, monthly',
  },
  {
    title: '120.00 USD, paid on December 02, 2026, Team add-on, annual',
    value: 'team-add-on',
    amount: '120.00 USD',
    date: 'December 02, 2026',
    description: 'Team add-on, annual',
  },
];
const noDescription = {
  title: '15.00 USD, paid on November 28, 2026',
  value: 'no-description',
  amount: '15.00 USD',
  date: 'November 28, 2026',
  description: '',
};
const none = { title: 'None of these', value: 'none' };

const twoPayments = {
  title: 'I found 2 payments I can refund. Which one do you mean?',
  payments,
  options: [...payments, none],
};

const variants = [
  { title: 'Two payments', state: twoPayments },
  {
    title: 'Payment without a description',
    state: {
      title: 'I found 1 payment I can refund. Is this the one you mean?',
      payments: [noDescription],
      options: [noDescription, none],
    },
  },
];

const oldCard = { title: twoPayments.title, options: twoPayments.options };
</script>

<template>
  <Story
    title="Widget/Components/Template/PaymentList"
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
          <PaymentList
            v-bind="state"
            @option-select="logEvent('optionSelect', $event)"
          />
        </div>
      </template>
    </Variant>
    <Variant title="Same message in the old options card" :init-state="oldCard">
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
