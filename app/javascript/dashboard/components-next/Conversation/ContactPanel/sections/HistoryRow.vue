<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { useSlaStatus } from 'dashboard/composables/useSlaStatus';
import { useCamelCase } from 'dashboard/composables/useTransformKeys';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import MessagePreview from 'dashboard/components-next/Conversation/ConversationCard/MessagePreview.vue';

const props = defineProps({
  conversation: { type: Object, required: true },
  inboxName: { type: String, default: '' },
  accountLabels: { type: Array, required: true },
});

const emit = defineEmits(['open']);

const MAX_VISIBLE_LABELS = 2;

const STATUS_DOT_CLASSES = {
  open: 'bg-n-blue-9',
  resolved: 'bg-n-teal-9',
  pending: 'bg-n-amber-9',
  snoozed: 'bg-n-slate-9',
};

const { t } = useI18n();
const exactTimestamp = useExactTimestamp();

const lastActivityAt = computed(() =>
  props.conversation.timestamp
    ? shortTimestamp(dynamicTime(props.conversation.timestamp))
    : ''
);

const labels = computed(() => {
  const titles = props.conversation.labels || [];
  return props.accountLabels.filter(({ title }) => titles.includes(title));
});

const visibleLabels = computed(() => labels.value.slice(0, MAX_VISIBLE_LABELS));
const hiddenLabels = computed(() => labels.value.slice(MAX_VISIBLE_LABELS));

const slaConversation = computed(() =>
  useCamelCase(props.conversation, { deep: true })
);
const appliedSla = computed(() => slaConversation.value.appliedSla);
const slaEvents = computed(() => slaConversation.value.slaEvents);
const { slaStatus } = useSlaStatus({
  appliedSla,
  chat: slaConversation,
  slaEvents,
});

const slaLabel = computed(() => {
  const { type, threshold } = slaStatus.value || {};
  if (!type || !appliedSla.value?.id) return '';
  const status = threshold || t('CONVERSATION.HEADER.SLA_STATUS.MISSED');
  return `${type.toUpperCase()} ${status}`;
});
</script>

<template>
  <div
    role="button"
    tabindex="0"
    class="flex flex-col gap-0.5 px-2 py-1.5 -mx-2 rounded-lg cursor-pointer outline-none transition-colors duration-150 hover:bg-n-alpha-1 dark:hover:bg-n-alpha-2 focus-visible:ring-1 focus-visible:ring-n-brand"
    @click="emit('open', $event)"
    @keydown.enter="emit('open', $event)"
  >
    <div class="flex items-center gap-1.5 text-xs text-n-slate-11">
      <span
        v-tooltip.top="
          $t(`CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.${conversation.status}.TEXT`)
        "
        class="flex-shrink-0 rounded-full size-1.5"
        :class="STATUS_DOT_CLASSES[conversation.status]"
      />
      <span class="min-w-0 truncate">
        {{
          $t('CONVERSATION_SIDEBAR.PANEL.HISTORY_META', {
            id: conversation.id,
            inbox: inboxName,
          })
        }}
      </span>
      <span
        v-tooltip.top="exactTimestamp(conversation.timestamp)"
        class="flex-shrink-0 ms-auto tabular-nums text-n-slate-10"
      >
        {{ lastActivityAt }}
      </span>
    </div>
    <MessagePreview
      :message="conversation.last_non_activity_message || {}"
      class="min-w-0 text-sm truncate text-n-slate-12"
    />
    <div
      v-if="slaLabel || labels.length"
      class="flex items-center min-w-0 gap-1 mt-1 overflow-hidden"
    >
      <Label
        v-if="slaLabel"
        :label="slaLabel"
        :color="slaStatus.isSlaMissed ? 'ruby' : 'slate'"
        compact
      >
        <template #icon>
          <Icon icon="i-lucide-flame" class="flex-shrink-0 size-3" />
        </template>
      </Label>
      <Label
        v-for="label in visibleLabels"
        :key="label.id"
        :label="label"
        compact
        class="min-w-0 !flex-shrink [&>span:last-child]:truncate"
      />
      <span
        v-if="hiddenLabels.length"
        v-tooltip.top="hiddenLabels.map(({ title }) => title).join(', ')"
        class="flex-shrink-0 text-xs tabular-nums text-n-slate-11"
      >
        {{
          $t('CONVERSATION_SIDEBAR.PANEL.OVERFLOW_COUNT', {
            count: hiddenLabels.length,
          })
        }}
      </span>
    </div>
  </div>
</template>
