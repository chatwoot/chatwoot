<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import ZbsTemplateButton from 'dashboard/components-next/Contacts/ZbsTemplateButton.vue';

// Mirrors ZaloOa::ConsultationWindow: Zalo OA replies are free for 48 hours after the customer's last
// message, and at most 8 of them; outside that Zalo may reject them, so a ZBS template is the way in.
const WINDOW_MS = 48 * 60 * 60 * 1000;
const FREE_LIMIT = 8;
const NEAR_LIMIT_AT = 6;
const MESSAGE_TYPE = { INCOMING: 0, OUTGOING: 1 };

const { t } = useI18n();
const currentChat = useMapGetter('getSelectedChat');
const inboxes = useMapGetter('inboxes/getInboxes');

const now = ref(Date.now());
let timer;
onMounted(() => {
  timer = setInterval(() => {
    now.value = Date.now();
  }, 60 * 1000);
});
onBeforeUnmount(() => clearInterval(timer));

// Group chats have no consultation window: group messages are free at any hour.
const isZaloOa = computed(
  () =>
    !currentChat.value?.group_thread &&
    inboxes.value.find(inbox => inbox.id === currentChat.value?.inbox_id)
      ?.channel_type === INBOX_TYPES.ZALO_OA
);
const messages = computed(() => currentChat.value?.messages || []);

// The loaded messages are live over the websocket; the stored timestamp covers a last customer
// message that has scrolled out of the loaded page.
const lastIncomingAt = computed(() => {
  const incoming = messages.value.filter(
    message => message.message_type === MESSAGE_TYPE.INCOMING
  );
  if (incoming.length) {
    return Math.max(...incoming.map(message => message.created_at)) * 1000;
  }
  const stored =
    currentChat.value?.additional_attributes?.zalo_oa_last_inbound_at;
  return stored ? Date.parse(stored) : null;
});

// Each attachment goes out as its own Zalo message; failed sends and ZBS templates do not count.
const sentCount = computed(() =>
  messages.value
    .filter(
      message =>
        message.message_type === MESSAGE_TYPE.OUTGOING &&
        !message.private &&
        message.status !== 'failed' &&
        !message.content_attributes?.zbs &&
        message.created_at * 1000 > lastIncomingAt.value
    )
    .reduce(
      (total, message) => total + Math.max(1, message.attachments?.length || 0),
      0
    )
);

const remainingMs = computed(() =>
  lastIncomingAt.value ? lastIncomingAt.value + WINDOW_MS - now.value : 0
);

const state = computed(() => {
  if (!lastIncomingAt.value) return 'never';
  if (remainingMs.value <= 0) return 'expired';
  if (sentCount.value >= FREE_LIMIT) return 'limit';
  if (sentCount.value >= NEAR_LIMIT_AT) return 'near';
  return 'open';
});

const remainingText = computed(() => {
  const totalMinutes = Math.max(0, Math.floor(remainingMs.value / 60000));
  return t('CONVERSATION.ZALO_OA_WINDOW.REMAINING', {
    hours: Math.floor(totalMinutes / 60),
    minutes: totalMinutes % 60,
  });
});

const message = computed(() => {
  const counts = { sent: sentCount.value, limit: FREE_LIMIT };
  return {
    open: t('CONVERSATION.ZALO_OA_WINDOW.OPEN', {
      time: remainingText.value,
      ...counts,
    }),
    near: t('CONVERSATION.ZALO_OA_WINDOW.NEAR', {
      time: remainingText.value,
      ...counts,
    }),
    limit: t('CONVERSATION.ZALO_OA_WINDOW.LIMIT', counts),
    expired: t('CONVERSATION.ZALO_OA_WINDOW.EXPIRED'),
    never: t('CONVERSATION.ZALO_OA_WINDOW.NEVER'),
  }[state.value];
});

const toneClass = computed(
  () =>
    ({
      open: 'bg-n-alpha-1 text-n-slate-11',
      near: 'bg-n-amber-3 text-n-amber-11',
    })[state.value] || 'bg-n-ruby-3 text-n-ruby-11'
);
const suggestsTemplate = computed(() =>
  ['limit', 'expired', 'never'].includes(state.value)
);
</script>

<template>
  <div>
    <div
      v-if="isZaloOa"
      class="flex flex-wrap items-center justify-between gap-2 px-3 py-2 mx-2 mt-2 text-sm rounded-lg"
      :class="toneClass"
    >
      <span>{{ message }}</span>
      <ZbsTemplateButton
        v-if="suggestsTemplate"
        :contact-id="currentChat.meta?.sender?.id"
        :phone="currentChat.meta?.sender?.phone_number || ''"
        :inbox-id="currentChat.inbox_id"
        :label="t('ZBS_TEMPLATES.BUTTON')"
        size="xs"
      />
    </div>
  </div>
</template>
