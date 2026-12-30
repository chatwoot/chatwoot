<script setup>
import { computed, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import CaretAnchoredPicker from './CaretAnchoredPicker.vue';

const cannedResponses = [
  {
    id: 1,
    title: 'refund-policy',
    subtitle: 'Refunds reach your account within five business days.',
    label: 'refund-policy',
    group: 'Billing',
    content:
      'Refunds reach your account within five business days. You will get an email from us as soon as the payment is on its way.',
  },
  {
    id: 2,
    title: 'invoice-copy',
    subtitle: 'You can download every invoice from the billing page.',
    label: 'invoice-copy',
    group: 'Billing',
    content:
      'You can download every invoice from the billing page of your account. Tell me the month you need and I will send it here too.',
  },
  {
    id: 3,
    title: 'reset-password',
    subtitle: 'Use the forgot password link on the sign-in screen.',
    label: 'reset-password',
    group: 'Account',
    content:
      'Use the forgot password link on the sign-in screen. The reset email arrives within a couple of minutes, so please check spam as well.',
  },
  {
    id: 4,
    title: 'shipping-delay',
    subtitle: 'Your order is running two days behind schedule.',
    label: 'shipping-delay',
    group: 'Orders',
    content:
      'Your order is running two days behind schedule because of a carrier delay. I have upgraded the delivery at no extra cost.',
  },
];

const caretPosition = { top: 12, height: 20 };

const reply = ref('Hi Marisol, thanks for writing in. /');
const search = ref('');
const isOpen = ref(true);

const matchingResponses = computed(() =>
  cannedResponses.filter(response =>
    response.title.includes(search.value.trim().toLowerCase())
  )
);

const insertResponse = response => {
  reply.value = response.content;
  isOpen.value = false;
};
</script>

<template>
  <Story
    title="Components/CaretAnchoredPicker"
    :layout="{ type: 'grid', width: '720px' }"
  >
    <Variant title="Canned responses with preview">
      <div class="p-4 space-y-3 h-96 bg-n-background">
        <div
          class="relative px-3 py-3 text-sm border min-h-24 rounded-xl border-n-weak bg-n-solid-1 text-n-slate-12"
        >
          {{ reply }}
          <CaretAnchoredPicker
            v-if="isOpen"
            v-model:search="search"
            :caret-position="caretPosition"
            :items="matchingResponses"
            search-placeholder="Search canned responses"
            empty-label="No canned responses found"
            @select="insertResponse"
            @close="isOpen = false"
          >
            <template #preview="{ item }">
              <p class="px-4 py-3 mb-0 text-sm text-n-slate-12">
                {{ item?.content }}
              </p>
            </template>
          </CaretAnchoredPicker>
        </div>
        <Button
          label="Open picker"
          size="sm"
          color="slate"
          @click="isOpen = true"
        />
      </div>
    </Variant>
  </Story>
</template>
