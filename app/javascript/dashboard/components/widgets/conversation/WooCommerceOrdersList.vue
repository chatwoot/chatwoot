<script setup>
import { computed, ref, watch } from 'vue';
import { useFunctionGetter } from 'dashboard/composables/store';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import WooCommerceAPI from 'dashboard/api/integrations/woocommerce';
import WooCommerceOrderItem from './WooCommerceOrderItem.vue';

const props = defineProps({
  contactId: {
    type: [Number, String],
    required: true,
  },
  compact: {
    type: Boolean,
    default: true,
  },
});

const COMPACT_ORDER_LIMIT = 5;

const contactId = computed(() => props.contactId);
const contact = useFunctionGetter('contacts/getContact', contactId);

const hasSearchableInfo = computed(
  () => !!contact.value?.email || !!contact.value?.phone_number
);

const { run, abort, isPending } = useAbortableRequest();
const stores = ref([]);
const error = ref('');
const isGenericError = computed(
  () => error.value === 'CONVERSATION_SIDEBAR.WOOCOMMERCE.ERROR'
);

const ordersForStore = store => {
  const orders = store.orders || [];
  if (props.compact) {
    return orders.slice(0, COMPACT_ORDER_LIMIT);
  }
  return orders;
};

const fetchOrders = async () => {
  error.value = '';
  stores.value = [];

  try {
    const response = await run(signal =>
      WooCommerceAPI.getOrders(props.contactId, signal)
    );
    if (!response) {
      return;
    }
    stores.value = response.data.stores || [];
  } catch (e) {
    error.value =
      e.response?.data?.error || 'CONVERSATION_SIDEBAR.WOOCOMMERCE.ERROR';
  }
};

watch(
  [() => props.contactId, hasSearchableInfo],
  () => {
    if (!hasSearchableInfo.value) {
      abort();
      error.value = '';
      stores.value = [];
      return;
    }
    fetchOrders();
  },
  { immediate: true }
);
</script>

<template>
  <div class="text-n-slate-12" :class="compact ? 'px-4 py-2' : 'px-6 py-4'">
    <div v-if="!hasSearchableInfo" class="text-center text-n-slate-12">
      {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.MISSING_CONTACT') }}
    </div>
    <div v-else-if="isPending" class="flex justify-center items-center p-4">
      <Spinner size="32" class="text-n-brand" />
    </div>
    <div v-else-if="error" class="text-center text-n-ruby-12">
      <template v-if="isGenericError">
        {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.ERROR') }}
      </template>
      <template v-else>{{ error }}</template>
    </div>
    <div v-else-if="!stores.length" class="text-center text-n-slate-12">
      {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.NO_ORDERS') }}
    </div>
    <div v-else class="flex flex-col gap-4">
      <section v-for="store in stores" :key="store.id">
        <h4 class="m-0 text-sm font-medium text-n-slate-12">
          {{ store.name }}
        </h4>
        <p v-if="store.error" class="mt-2 mb-0 text-center text-n-ruby-12">
          {{ store.error }}
        </p>
        <p
          v-else-if="!ordersForStore(store).length"
          class="mt-2 mb-0 text-center text-n-slate-12"
        >
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.NO_ORDERS') }}
        </p>
        <div v-else>
          <WooCommerceOrderItem
            v-for="order in ordersForStore(store)"
            :key="order.id"
            :order="order"
            :expandable="!compact"
          />
        </div>
      </section>
    </div>
  </div>
</template>
