<script setup>
// Generic rich blocks for bot messages, rendered under the message text.
// A bot adds `content_attributes.blocks` (an array) to a message; the message
// text is required and stays the fallback for agents, other channels and older widgets.
//
//   header       { text, subtext? }
//   text         { text }                      markdown, sanitised like any message
//   stat         { label, value, caption?, tone? }
//   fields       { items: [{ label, value }] }
//   list         { title?, items: [{ icon?, title, subtitle?, value?, tone?, badge?: { text, tone? } }] }
//   notice       { text, icon?, tone? }
//   image        { url, alt? }
//   divider      {}
//   actions      { items: [{ type: 'reply' | 'link' | 'postback', text, value?, url?, payload? }] }
//                link needs url, postback needs payload
//   secure_input { label, length, payload }      digits go to the host page, never into the chat
//
// Values arrive formatted by the bot (for example "£1,240.50"), so the widget
// needs no domain knowledge. Unknown block types and icons are ignored.
import { computed, ref } from 'vue';
import { useStore } from 'vuex';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import { IFrameHelper, RNHelper } from 'widget/helpers/utils';

const props = defineProps({
  blocks: { type: Array, required: true },
});

const MAX_BLOCKS = 20;
const MAX_ITEMS = 12;
// Tailwind compiles icon classes it can see, so the allowed icons are listed here.
const ICONS = {
  'arrow-up-right': 'i-lucide-arrow-up-right',
  'arrow-down-left': 'i-lucide-arrow-down-left',
  'credit-card': 'i-lucide-credit-card',
  wallet: 'i-lucide-wallet',
  landmark: 'i-lucide-landmark',
  receipt: 'i-lucide-receipt',
  'shield-check': 'i-lucide-shield-check',
  'shield-alert': 'i-lucide-shield-alert',
  lock: 'i-lucide-lock-keyhole',
  mail: 'i-lucide-mail',
  phone: 'i-lucide-smartphone',
  headset: 'i-lucide-headset',
  clock: 'i-lucide-clock',
  check: 'i-lucide-check',
  alert: 'i-lucide-triangle-alert',
  info: 'i-lucide-info',
};
const TONES = {
  neutral: { text: 'text-n-slate-12', soft: 'bg-n-slate-3 text-n-slate-11' },
  success: { text: 'text-n-teal-11', soft: 'bg-n-teal-3 text-n-teal-11' },
  warning: { text: 'text-n-amber-11', soft: 'bg-n-amber-3 text-n-amber-11' },
  danger: { text: 'text-n-ruby-11', soft: 'bg-n-ruby-3 text-n-ruby-11' },
  info: { text: 'text-n-iris-11', soft: 'bg-n-iris-3 text-n-iris-11' },
};

const store = useStore();
const { formatMessage } = useMessageFormatter();
// Bot-supplied keys never reach inherited properties such as `__proto__`.
const lookup = (table, key) =>
  Object.prototype.hasOwnProperty.call(table, key) ? table[key] : undefined;

// Postbacks go to the app hosting the widget: the embedding page or a React Native WebView.
// The popout window has no host, so postback buttons and secure input are left out there
// instead of being silently consumed.
const postbackHost =
  (IFrameHelper.isIFrame() && IFrameHelper) ||
  (RNHelper.isRNWebView() && RNHelper) ||
  null;
const canPostBack = Boolean(postbackHost);
// Reply buttons follow the reply box: hidden when the inbox closes resolved conversations to replies.
const conversationAttributes = computed(
  () => store.getters['conversationAttributes/getConversationParams']
);
const canReply = computed(() => {
  const { allowMessagesAfterResolved } = window.chatwootWebChannel || {};
  return (
    allowMessagesAfterResolved ||
    conversationAttributes.value.status !== 'resolved'
  );
});
const isHttpUrl = url => typeof url === 'string' && /^https?:\/\//i.test(url);
const hasText = value => typeof value === 'string' && value.trim() !== '';
const itemsOf = block =>
  Array.isArray(block.items) ? block.items.slice(0, MAX_ITEMS) : [];
const ACTION_CHECKS = {
  reply: () => canReply.value,
  link: action => isHttpUrl(action.url),
  postback: action => canPostBack && action.payload !== undefined,
};
const actionsOf = block =>
  itemsOf(block).filter(
    action =>
      hasText(action.text) &&
      Boolean(lookup(ACTION_CHECKS, action.type)?.(action))
  );
// A block shows only when it has something to render; unknown types never do.
const RENDERABLE = {
  header: block => hasText(block.text),
  text: block => hasText(block.text),
  stat: block => hasText(block.value),
  fields: block => itemsOf(block).length > 0,
  list: block => itemsOf(block).length > 0,
  notice: block => hasText(block.text),
  image: block => isHttpUrl(block.url),
  divider: () => true,
  actions: block => actionsOf(block).length > 0,
  secure_input: block => canPostBack && block.payload !== undefined,
};
const isRenderable = block => Boolean(lookup(RENDERABLE, block.type)?.(block));
// Each block keeps its position in the message, so the used state stays with the right block
// when another block appears or disappears (for example, reply buttons once a chat is resolved).
const visibleBlocks = computed(() =>
  props.blocks
    .slice(0, MAX_BLOCKS)
    .map((block, index) => ({ block, index }))
    .filter(({ block }) => isRenderable(block))
);
const icon = name => lookup(ICONS, name) || null;
const tone = name => lookup(TONES, name) || TONES.neutral;

// A tapped reply or a sent code disables its block, so it can't be used twice.
const used = ref({});
const reply = (index, action) => {
  used.value = { ...used.value, [index]: true };
  store.dispatch('conversation/sendMessage', {
    content: action.value || action.text,
  });
};
const postback = (index, payload, extra = {}) => {
  used.value = { ...used.value, [index]: true };
  postbackHost.sendMessage({ event: 'postback', data: { payload, ...extra } });
};

const codes = ref({});
const onCodeInput = (index, block, event) => {
  const length = Math.min(Math.max(Number(block.length) || 4, 4), 8);
  const digits = event.target.value.replace(/\D/g, '').slice(0, length);
  codes.value = { ...codes.value, [index]: digits };
  if (digits.length === length) {
    postback(index, block.payload, { value: digits });
    codes.value = { ...codes.value, [index]: '' };
  }
};
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div
    v-if="visibleBlocks.length"
    class="mt-2 flex w-72 max-w-full flex-col gap-3 rounded-2xl border border-solid border-n-weak bg-n-background p-4 text-n-slate-12"
  >
    <template v-for="{ block, index } in visibleBlocks" :key="index">
      <div v-if="block.type === 'header'">
        <div class="text-sm font-semibold">{{ block.text }}</div>
        <div v-if="block.subtext" class="text-xs text-n-slate-11">
          {{ block.subtext }}
        </div>
      </div>

      <div
        v-else-if="block.type === 'text'"
        v-dompurify-html="formatMessage(block.text || '', false)"
        class="text-sm"
      />

      <div v-else-if="block.type === 'stat'">
        <div class="text-xs text-n-slate-11">{{ block.label }}</div>
        <div
          class="text-2xl font-semibold tabular-nums"
          :class="tone(block.tone).text"
        >
          {{ block.value }}
        </div>
        <div v-if="block.caption" class="text-xs text-n-slate-11">
          {{ block.caption }}
        </div>
      </div>

      <dl v-else-if="block.type === 'fields'" class="m-0 flex flex-col">
        <div
          v-for="(field, fieldIndex) in itemsOf(block)"
          :key="fieldIndex"
          class="flex justify-between gap-3 border-b border-solid border-n-weak py-1.5 text-sm last:border-b-0"
        >
          <dt class="text-n-slate-11">{{ field.label }}</dt>
          <dd class="m-0 text-end font-medium">{{ field.value }}</dd>
        </div>
      </dl>

      <div v-else-if="block.type === 'list'">
        <div
          v-if="block.title"
          class="mb-1 text-xs font-medium text-n-slate-11"
        >
          {{ block.title }}
        </div>
        <div
          v-for="(item, itemIndex) in itemsOf(block)"
          :key="itemIndex"
          class="flex items-center gap-3 border-b border-solid border-n-weak py-2 last:border-b-0"
        >
          <span
            v-if="icon(item.icon)"
            class="flex size-8 shrink-0 items-center justify-center rounded-lg bg-n-slate-3"
          >
            <span
              :class="[icon(item.icon), tone(item.tone).text]"
              class="size-4"
            />
          </span>
          <span class="min-w-0 flex-1">
            <span class="block break-words text-sm font-medium">{{
              item.title
            }}</span>
            <span
              v-if="item.subtitle"
              class="block truncate text-xs text-n-slate-11"
            >
              {{ item.subtitle }}
            </span>
          </span>
          <span class="flex flex-col items-end gap-1">
            <span
              v-if="item.value"
              class="text-sm font-semibold tabular-nums"
              :class="tone(item.tone).text"
            >
              {{ item.value }}
            </span>
            <span
              v-if="item.badge && item.badge.text"
              class="rounded-full px-2 py-0.5 text-[0.6875rem] font-medium"
              :class="tone(item.badge.tone).soft"
            >
              {{ item.badge.text }}
            </span>
          </span>
        </div>
      </div>

      <div
        v-else-if="block.type === 'notice'"
        class="flex items-center gap-2 rounded-xl px-3 py-2 text-xs"
        :class="tone(block.tone).soft"
      >
        <span
          v-if="icon(block.icon)"
          :class="icon(block.icon)"
          class="size-4 shrink-0"
        />
        <span>{{ block.text }}</span>
      </div>

      <img
        v-else-if="block.type === 'image'"
        :src="block.url"
        :alt="block.alt || ''"
        class="w-full rounded-xl"
      />

      <hr v-else-if="block.type === 'divider'" class="m-0 border-n-weak" />

      <div v-else-if="block.type === 'actions'" class="flex flex-wrap gap-2">
        <template
          v-for="(action, actionIndex) in actionsOf(block)"
          :key="actionIndex"
        >
          <a
            v-if="action.type === 'link'"
            :href="action.url"
            target="_blank"
            rel="noopener noreferrer nofollow"
            class="rounded-full border border-solid border-[var(--widget-color)] px-3 py-1.5 text-sm text-[var(--widget-color)] no-underline"
          >
            {{ action.text }}
          </a>
          <button
            v-else
            type="button"
            :disabled="used[index]"
            class="rounded-full border border-solid border-[var(--widget-color)] bg-transparent px-3 py-1.5 text-sm text-[var(--widget-color)] disabled:opacity-50"
            @click="
              action.type === 'reply'
                ? reply(index, action)
                : postback(index, action.payload)
            "
          >
            {{ action.text }}
          </button>
        </template>
      </div>

      <div
        v-else-if="block.type === 'secure_input'"
        class="flex flex-col gap-2"
      >
        <span class="flex items-center gap-2 text-xs text-n-slate-11">
          <span
            class="i-lucide-lock-keyhole size-3.5 shrink-0 text-[var(--widget-color)]"
          />
          {{ block.label }}
        </span>
        <input
          :aria-label="block.label"
          type="password"
          inputmode="numeric"
          autocomplete="off"
          :maxlength="Math.min(Math.max(Number(block.length) || 4, 4), 8)"
          :disabled="used[index]"
          :value="codes[index] || ''"
          class="rounded-xl border border-solid border-n-weak bg-n-background px-3 py-2 text-center text-xl tracking-[0.5em] text-n-slate-12 disabled:opacity-50"
          @input="onCodeInput(index, block, $event)"
        />
        <span v-if="used[index]" class="text-xs text-n-teal-11">
          {{ $t('CHAT_BLOCKS.SECURE_INPUT_SENT') }}
        </span>
      </div>
    </template>
  </div>
</template>
