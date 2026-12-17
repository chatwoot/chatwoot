<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { useToggle } from '@vueuse/core';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  note: {
    type: Object,
    required: true,
  },
  writtenBy: {
    type: String,
    required: true,
  },
  allowDelete: {
    type: Boolean,
    default: false,
  },
  collapsible: {
    type: Boolean,
    default: false,
  },
  allowPin: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['delete', 'togglePin']);

const exactTimestamp = useExactTimestamp();

const [isExpanded, toggleExpanded] = useToggle();
const { t } = useI18n();
const { formatMessage, getPlainText } = useMessageFormatter();

// About four lines of text at the side panel's width.
const PREVIEW_LENGTH = 160;
// Shorter notes are shown whole: folding away a line or two is not worth a toggle.
const COLLAPSE_LENGTH = 240;

const plainText = computed(() => getPlainText(props.note.content || ''));

const canCollapse = computed(
  () => props.collapsible && plainText.value.length > COLLAPSE_LENGTH
);

// Plain text cut at a word, so the toggle can follow it on the same line.
const preview = computed(() => {
  const lastSpace = plainText.value.lastIndexOf(' ', PREVIEW_LENGTH);
  const cutAt = lastSpace > 0 ? lastSpace : PREVIEW_LENGTH;
  return `${plainText.value.slice(0, cutAt).replace(/[\s.,;:]+$/, '')}…`;
});

const handleDelete = () => {
  emit('delete', props.note.id);
};
</script>

<template>
  <div class="flex flex-col gap-2 border-b border-n-strong group/note">
    <div class="flex items-center justify-between gap-2">
      <div class="flex items-center gap-1.5 min-w-0">
        <Avatar
          :name="note?.user?.name || 'Bot'"
          :src="
            note?.user?.name
              ? note?.user?.thumbnail
              : '/assets/images/chatwoot_bot.png'
          "
          :size="16"
          rounded-full
        />
        <div class="flex items-center min-w-0 gap-1 text-sm text-n-slate-11">
          <span class="min-w-0 font-medium truncate text-n-slate-12">
            {{ writtenBy }}
          </span>
          <span class="flex-shrink-0">
            {{ t('CONTACTS_LAYOUT.SIDEBAR.NOTES.WROTE') }}
          </span>
          <span
            v-tooltip.top="{
              content: exactTimestamp(note.createdAt),
              delay: { show: 500, hide: 0 },
            }"
            class="flex-shrink-0 font-medium text-n-slate-12"
          >
            {{ shortTimestamp(dynamicTime(note.createdAt), true) }}
          </span>
        </div>
        <span
          v-if="allowPin && note.pinned"
          v-tooltip.top="t('CONTACTS_LAYOUT.SIDEBAR.NOTES.PINNED')"
          class="flex-shrink-0 i-lucide-pin size-3.5 text-n-slate-10"
        />
      </div>
      <div
        class="flex items-center flex-shrink-0 gap-1 opacity-0 group-hover/note:opacity-100 focus-within:opacity-100"
      >
        <Button
          v-if="allowPin"
          v-tooltip.top="
            note.pinned
              ? t('CONTACTS_LAYOUT.SIDEBAR.NOTES.UNPIN')
              : t('CONTACTS_LAYOUT.SIDEBAR.NOTES.PIN')
          "
          variant="ghost"
          color="slate"
          size="xs"
          :icon="note.pinned ? 'i-lucide-pin-off' : 'i-lucide-pin'"
          @click="emit('togglePin', note)"
        />
        <Button
          v-if="allowDelete"
          variant="ghost"
          color="ruby"
          size="xs"
          icon="i-lucide-trash"
          @click="handleDelete"
        />
      </div>
    </div>
    <div class="text-sm leading-relaxed text-n-slate-12">
      <span v-if="canCollapse && !isExpanded" class="break-words">
        {{ preview }}
      </span>
      <!-- Same line height as the preview, so the lines above the cut stay put when it opens. The last paragraph runs inline so the toggle follows its final word. -->
      <p
        v-else
        v-dompurify-html="formatMessage(note.content || '')"
        class="mb-0 prose-sm leading-relaxed prose-p:text-sm prose-p:leading-relaxed prose-p:mb-1 prose-p:mt-0 prose-ul:mb-1 prose-ul:mt-0 text-n-slate-12"
        :class="{ 'inline [&>p:last-child]:inline': canCollapse }"
      />
      <button
        v-if="canCollapse"
        type="button"
        class="p-0 ms-1 text-sm font-medium leading-relaxed text-n-slate-11 hover:text-n-slate-12 hover:underline focus-visible:underline outline-none"
        @click="toggleExpanded()"
      >
        {{
          isExpanded
            ? t('CONTACTS_LAYOUT.SIDEBAR.NOTES.COLLAPSE')
            : t('CONTACTS_LAYOUT.SIDEBAR.NOTES.EXPAND')
        }}
      </button>
    </div>
  </div>
</template>
