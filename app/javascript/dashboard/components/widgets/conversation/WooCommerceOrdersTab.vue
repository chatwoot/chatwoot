<script setup>
import WooCommerceOrdersList from './WooCommerceOrdersList.vue';

defineProps({
  contactId: {
    type: [Number, String],
    required: true,
  },
});
</script>

<template>
  <WooCommerceOrdersList :contact-id="contactId" :compact="false" />
</template>
