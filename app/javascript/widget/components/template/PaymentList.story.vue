<script setup>
import { logEvent } from '@chatwoot/showcase/client';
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

const variants = [
  {
    title: 'Two payments',
    state: {
      title: 'I found 2 payments I can refund. Which one do you mean?',
      payments,
      options: [...payments, none],
    },
  },
  {
    title: 'Payment without a description',
    state: {
      title: 'I found 1 payment I can refund. Is this the one you mean?',
      payments: [noDescription],
      options: [noDescription, none],
    },
  },
];
</script>

<template>
  <Story
    title="Widget/Components/Template/PaymentList"
    :layout="{ type: 'grid', width: 400 }"
  >
    <Variant
      v-for="variant in variants"
      :key="variant.title"
      :title="variant.title"
      :init-state="variant.state"
    >
      <template #default="{ state }">
        <div
          class="p-4 bg-n-slate-2 [&>div]:rounded-[1.25rem] [&>div]:shadow-sm"
        >
          <PaymentList
            v-bind="state"
            @option-select="logEvent('optionSelect', $event)"
          />
        </div>
      </template>
    </Variant>
  </Story>
</template>
