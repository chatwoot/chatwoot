<script setup>
import { useStore } from 'vuex';
import { logEvent } from '@chatwoot/showcase/client';
import Confirmation from './Confirmation.vue';

const store = useStore();

if (!store.hasModule('appConfig')) {
  store.registerModule('appConfig', {
    namespaced: true,
    getters: { getWidgetColor: () => '#1f93ff' },
  });
}

const state = {
  message:
    'Refund 29.00 USD, paid on December 16, 2026, Pro plan, monthly? The full amount goes back to the payment method you used. A refund cannot be undone.',
  options: [
    { title: 'Yes, refund 29.00 USD', value: 'accept' },
    { title: 'No, pick another payment', value: 'decline' },
  ],
};
</script>

<template>
  <Story
    title="Widget/Components/Template/Confirmation"
    :layout="{ type: 'grid', width: 400 }"
  >
    <Variant title="Refund confirmation" :init-state="state">
      <template #default="{ state: confirmation }">
        <div
          class="p-4 bg-n-slate-2 [&>div]:rounded-[1.25rem] [&>div]:shadow-sm"
        >
          <Confirmation
            v-bind="confirmation"
            @option-select="logEvent('optionSelect', $event)"
          />
        </div>
      </template>
    </Variant>
  </Story>
</template>
