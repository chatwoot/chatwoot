<script setup>
import { ref } from 'vue';
import CardLayout from './CardLayout.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const article = {
  title: 'Refund policy for annual plans',
  summary:
    'Customers on an annual plan can request a prorated refund within 30 days of renewal.',
};

const campaign = {
  title: 'Welcome back offer',
  details: 'Sent from Harbor Lane Support on Mar 12',
};

const contact = {
  name: 'Odalys Brennecke',
  email: 'odalys.brennecke@harborlane.test',
  lastSeen: 'Last seen 2 days ago from Rotterdam, Netherlands.',
};

const clickCount = ref(0);
</script>

<template>
  <Story
    title="Components/CardLayout"
    :layout="{ type: 'grid', width: '640px' }"
  >
    <Variant title="Column">
      <div class="p-4 bg-n-background">
        <CardLayout @click="clickCount += 1">
          <span class="text-base font-medium text-n-slate-12">
            {{ article.title }}
          </span>
          <span class="text-sm text-n-slate-11">{{ article.summary }}</span>
          <span class="text-sm text-n-slate-10">
            {{ `Card clicked ${clickCount} times` }}
          </span>
        </CardLayout>
      </div>
    </Variant>

    <Variant title="Row">
      <div class="p-4 bg-n-background">
        <CardLayout layout="row">
          <div class="flex flex-col min-w-0 gap-1">
            <span class="text-base font-medium text-n-slate-12">
              {{ campaign.title }}
            </span>
            <span class="text-sm text-n-slate-11">{{ campaign.details }}</span>
          </div>
          <div class="flex items-center gap-2">
            <Button icon="i-lucide-pencil" slate sm />
            <Button icon="i-lucide-trash" ruby sm />
          </div>
        </CardLayout>
      </div>
    </Variant>

    <Variant title="Selectable with after slot">
      <div class="p-4 bg-n-background">
        <CardLayout selectable>
          <span class="text-base font-medium text-n-slate-12">
            {{ contact.name }}
          </span>
          <span class="text-sm text-n-slate-11">{{ contact.email }}</span>
          <template #after>
            <div class="p-6 text-sm border-t border-n-strong text-n-slate-11">
              {{ contact.lastSeen }}
            </div>
          </template>
        </CardLayout>
      </div>
    </Variant>
  </Story>
</template>
