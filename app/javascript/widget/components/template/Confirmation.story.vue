<script setup>
import { ref } from 'vue';
import { logEvent } from '@chatwoot/showcase/client';
import ChatOptions from 'shared/components/ChatOptions.vue';
import WidgetStory from 'widget/components/story/WidgetStory.vue';
import Confirmation from './Confirmation.vue';

const widgetColor = ref('#1f93ff');

const confirmation = {
  message:
    'Refund 29.00 USD, paid on December 16, 2026, Pro plan, monthly? The full amount goes back to the payment method you used. A refund cannot be undone.',
  options: [
    { title: 'Yes, refund 29.00 USD', value: 'accept' },
    { title: 'No, pick another payment', value: 'decline' },
  ],
};

const oldCard = { title: confirmation.message, options: confirmation.options };
</script>

<template>
  <Story
    title="Widget/Components/Template/Confirmation"
    :layout="{ type: 'grid', width: 320 }"
  >
    <WidgetStory v-model="widgetColor" />
    <Variant title="Refund confirmation" :init-state="confirmation">
      <template #default="{ state }">
        <div class="p-4 bg-n-slate-2 dark:bg-n-solid-1">
          <Confirmation
            v-bind="state"
            :widget-color="widgetColor"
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
