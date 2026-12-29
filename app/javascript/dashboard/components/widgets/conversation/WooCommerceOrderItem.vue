<script setup>
import { computed, ref } from 'vue';
import { format } from 'date-fns';

const props = defineProps({
  order: {
    type: Object,
    required: true,
  },
  expandable: {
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

const expanded = ref(false);

const HAS_EXPLICIT_OFFSET = /Z$|[+-]\d{2}:?\d{2}$/;

const formattedDate = computed(() => {
  if (!props.order.created_at) {
    return '';
  }
  const timestamp = HAS_EXPLICIT_OFFSET.test(props.order.created_at)
    ? props.order.created_at
    : `${props.order.created_at}Z`;
  return format(new Date(timestamp), 'MMM d, yyyy');
});

const formattedTotal = computed(() => {
  return new Intl.NumberFormat('en', {
    style: 'currency',
    currency: props.order.currency || 'USD',
  }).format(props.order.total);
});

const statusClass = computed(() => {
  return STATUS_CLASSES[props.order.status] || 'bg-n-solid-3 text-n-slate-12';
});

const lineItems = computed(() => props.order.line_items || []);
const hasLineItems = computed(() => lineItems.value.length > 0);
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
    <button
      v-if="expandable && hasLineItems"
      type="button"
      data-testid="woocommerce-order-toggle"
      class="flex items-center gap-1 text-sm text-n-slate-11"
      :aria-expanded="expanded"
      @click="expanded = !expanded"
    >
      <i
        class="size-4"
        :class="expanded ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
      />
      <span v-if="expanded">
        {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.COLLAPSE') }}
      </span>
      <span v-else>
        {{ $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.EXPAND') }}
      </span>
    </button>
    <ul
      v-if="expanded && hasLineItems"
      class="m-0 flex flex-col gap-1 ps-0 list-none"
    >
      <li
        v-for="(item, index) in lineItems"
        :key="`${item.name}-${index}`"
        class="flex justify-between gap-2 text-sm text-n-slate-11"
      >
        <span class="truncate">{{ item.name }}</span>
        <span class="shrink-0">
          {{
            $t('CONVERSATION_SIDEBAR.WOOCOMMERCE.LINE_ITEM_QUANTITY', {
              quantity: item.quantity,
            })
          }}
        </span>
      </li>
    </ul>
  </div>
</template>
