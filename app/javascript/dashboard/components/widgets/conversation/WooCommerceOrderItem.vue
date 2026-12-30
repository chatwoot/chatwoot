<script setup>
import { computed, reactive } from 'vue';
import { format } from 'date-fns';

const props = defineProps({
  order: {
    type: Object,
    required: true,
  },
  detailed: {
    type: Boolean,
    default: false,
  },
});

const STATUS_CLASSES = {
  completed: 'bg-n-teal-5 text-n-teal-12',
  processing: 'bg-n-amber-3 text-n-amber-11',
  pending: 'bg-n-solid-3 text-n-slate-12',
  'on-hold': 'bg-n-solid-3 text-n-slate-12',
  cancelled: 'bg-n-ruby-5 text-n-ruby-12',
  refunded: 'bg-n-ruby-5 text-n-ruby-12',
  failed: 'bg-n-ruby-5 text-n-ruby-12',
};

const HAS_EXPLICIT_OFFSET = /Z$|[+-]\d{2}:?\d{2}$/;
const failedImages = reactive({});

const formattedDate = computed(() => {
  if (!props.order.created_at) {
    return '';
  }
  const timestamp = HAS_EXPLICIT_OFFSET.test(props.order.created_at)
    ? props.order.created_at
    : `${props.order.created_at}Z`;
  return format(new Date(timestamp), 'MMM d, yyyy');
});

const formatCurrency = amount => {
  return new Intl.NumberFormat('en', {
    style: 'currency',
    currency: props.order.currency || 'USD',
  }).format(amount);
};

const formattedTotal = computed(() => formatCurrency(props.order.total));

const statusClass = computed(() => {
  return STATUS_CLASSES[props.order.status] || 'bg-n-solid-3 text-n-slate-12';
});

const presentValues = values => values.filter(value => value);

const personName = person => {
  return presentValues([person?.first_name, person?.last_name]).join(' ');
};

const personAddress = person => {
  return presentValues([
    person?.address_1,
    person?.address_2,
    person?.city,
    person?.state,
    person?.postcode,
    person?.country,
  ]).join(', ');
};

const billing = computed(() => props.order.billing || {});
const shipping = computed(() => props.order.shipping || {});
const shippingLines = computed(() => props.order.shipping_lines || []);
const lineItems = computed(() => props.order.line_items || []);

const buyerName = computed(() => personName(billing.value));
const buyerAddress = computed(() => personAddress(billing.value));
const hasBuyer = computed(() => {
  return Boolean(
    buyerName.value ||
      billing.value.company ||
      billing.value.email ||
      billing.value.phone ||
      buyerAddress.value
  );
});

const shippingName = computed(() => personName(shipping.value));
const shippingAddress = computed(() => personAddress(shipping.value));
const hasShipping = computed(() => {
  return Boolean(
    shippingName.value ||
      shipping.value.company ||
      shippingAddress.value ||
      shippingLines.value.length
  );
});

const hideImage = index => {
  failedImages[index] = true;
};
</script>

<template>
  <div
    data-testid="woocommerce-order"
    class="py-3 border-b border-n-weak last:border-b-0 flex flex-col gap-1.5"
  >
    <div class="flex justify-between items-center gap-2">
      <a
        :href="order.admin_url"
        target="_blank"
        rel="noopener noreferrer"
        class="hover:underline text-n-slate-12 cursor-pointer truncate font-medium"
      >
        {{
          $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.ORDER_ID', {
            number: order.number,
          })
        }}
        <i class="i-lucide-external-link ps-1" />
      </a>
      <div
        :class="statusClass"
        class="text-xs px-2 py-1 rounded capitalize truncate"
      >
        <template v-if="order.status === 'pending'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.PENDING') }}
        </template>
        <template v-else-if="order.status === 'processing'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.PROCESSING') }}
        </template>
        <template v-else-if="order.status === 'on-hold'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.ON_HOLD') }}
        </template>
        <template v-else-if="order.status === 'completed'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.COMPLETED') }}
        </template>
        <template v-else-if="order.status === 'cancelled'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.CANCELLED') }}
        </template>
        <template v-else-if="order.status === 'refunded'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.REFUNDED') }}
        </template>
        <template v-else-if="order.status === 'failed'">
          {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.STATUS.FAILED') }}
        </template>
        <template v-else>{{ order.status }}</template>
      </div>
    </div>
    <div class="text-sm text-n-slate-12">
      <span class="text-n-slate-11 border-e border-n-weak pe-2">
        {{ formattedDate }}
      </span>
      <span class="text-n-slate-11 ps-2">
        {{ formattedTotal }}
      </span>
    </div>
    <div
      v-if="detailed && hasBuyer"
      data-testid="woocommerce-order-buyer"
      class="flex flex-col gap-1 text-sm text-n-slate-11"
    >
      <h5 class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.BUYER') }}
      </h5>
      <p v-if="buyerName" class="m-0">{{ buyerName }}</p>
      <p v-if="billing.company" class="m-0">{{ billing.company }}</p>
      <p v-if="billing.email" class="m-0">{{ billing.email }}</p>
      <p v-if="billing.phone" class="m-0">{{ billing.phone }}</p>
      <p v-if="buyerAddress" class="m-0">{{ buyerAddress }}</p>
    </div>
    <div
      v-if="detailed && hasShipping"
      data-testid="woocommerce-order-shipping"
      class="flex flex-col gap-1 text-sm text-n-slate-11"
    >
      <h5 class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.SHIPPING') }}
      </h5>
      <p v-if="shippingName" class="m-0">{{ shippingName }}</p>
      <p v-if="shipping.company" class="m-0">{{ shipping.company }}</p>
      <p v-if="shippingAddress" class="m-0">{{ shippingAddress }}</p>
      <p
        v-for="(line, index) in shippingLines"
        :key="`${line.method_title}-${index}`"
        class="m-0"
      >
        {{ line.method_title }}
        <span v-if="line.total"> · {{ formatCurrency(line.total) }}</span>
      </p>
    </div>
    <div
      v-if="detailed && lineItems.length"
      data-testid="woocommerce-order-products"
      class="flex flex-col gap-2"
    >
      <h5 class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.PRODUCTS') }}
      </h5>
      <div
        v-for="(item, index) in lineItems"
        :key="`${item.name}-${index}`"
        data-testid="woocommerce-order-product"
        class="flex items-start gap-2"
      >
        <img
          v-if="item.image_url && !failedImages[index]"
          data-testid="woocommerce-order-product-image"
          :src="item.image_url"
          :alt="item.name"
          class="size-10 rounded object-cover"
          @error="hideImage(index)"
        />
        <div class="min-w-0 flex-1">
          <p class="m-0 text-sm text-n-slate-12 truncate">{{ item.name }}</p>
          <p v-if="item.sku" class="m-0 text-sm text-n-slate-11">
            {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.SKU', { sku: item.sku }) }}
          </p>
          <p class="m-0 text-sm text-n-slate-11">
            {{
              $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.LINE_ITEM_QUANTITY', {
                quantity: item.quantity,
              })
            }}
            · {{ formatCurrency(item.total) }}
          </p>
        </div>
      </div>
    </div>
  </div>
</template>
