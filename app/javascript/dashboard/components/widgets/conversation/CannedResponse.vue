<script setup>
import { computed, inject, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { picoSearch } from '@chatwoot/pico-search';
import { getFileInfo } from '@chatwoot/utils';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import {
  VISIBILITY,
  getCannedAttachments,
} from 'dashboard/helper/cannedResponseHelper';
import {
  resolveVariablesInMessage,
  stripUnsupportedFormatting,
} from 'dashboard/helper/editorHelper';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import { isolateNumbers } from 'shared/helpers/bidiNumbers';
import { getTextDirection } from 'shared/helpers/textDirection';
import { escapeHtml } from 'shared/helpers/HTMLSanitizer';
import FileIcon from 'dashboard/components-next/icon/FileIcon.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CaretAnchoredPicker from 'dashboard/components-next/preview-picker/CaretAnchoredPicker.vue';

const props = defineProps({
  caretPosition: {
    type: Object,
    default: null,
  },
  searchKey: {
    type: String,
    default: '',
  },
  variables: {
    type: Object,
    default: () => ({}),
  },
  schema: {
    type: Object,
    default: null,
  },
});

const emit = defineEmits(['replace', 'close', 'removeTrigger']);

// Characters kept before the match when a snippet has to skip ahead
const SNIPPET_LEAD = 24;
const HIGHLIGHT_CLASS = 'text-n-blue-text';

const store = useStore();
const { t } = useI18n();
const attachmentChannel = inject('attachmentChannel', ref(null));
const { getPlainText, formatMessage, normalizeForSearch, highlightContent } =
  useMessageFormatter();

const cannedResponses = useMapGetter('getCannedResponses');
const uiFlags = useMapGetter('getUIFlags');
// The trigger can already be followed by text, from a draft or a caret moved back onto it
const searchQuery = ref(props.searchKey);

const searchTerm = computed(() => searchQuery.value.trim());
const normalizedTerm = computed(() => normalizeForSearch(searchTerm.value));

// An empty term makes `highlightContent`'s regex match at every position, wrapping the
// whole string in empty spans
const highlightMatches = text =>
  searchTerm.value
    ? highlightContent(text, searchTerm.value, HIGHLIGHT_CLASS)
    : escapeHtml(isolateNumbers(text));

const buildSnippet = text => {
  const normalizedText = normalizeForSearch(text).toLowerCase();
  if (normalizedText.length !== text.length) return text;

  const index = normalizedText.indexOf(normalizedTerm.value.toLowerCase());
  if (index <= SNIPPET_LEAD) return text;

  return `…${text.slice(index - SNIPPET_LEAD)}`;
};

// Both steps mirror what insertion does: variables are substituted, then formatting the
// channel's schema cannot carry is stripped. Previewing the raw content would advertise
// styling the message never ends up with.
const resolveContent = message =>
  stripUnsupportedFormatting(
    resolveVariablesInMessage(message, props.variables),
    props.schema
  );

const getPreviewFiles = response => {
  if (!attachmentChannel.value) return [];

  const { attachments, blockedFiles } = getCannedAttachments(
    response,
    attachmentChannel.value
  );
  return [
    ...attachments,
    ...blockedFiles.map(file => ({ ...file, isBlocked: true })),
  ];
};

// Raw content, so the open conversation's contact never changes the results
const records = computed(() =>
  cannedResponses.value.map(
    ({ id, short_code: shortCode, content, files, visibility }) => {
      const plainText = getPlainText(content)
        .normalize('NFC')
        .replace(/\s+/g, ' ')
        .trim();
      return {
        id,
        content,
        files,
        isPersonal: visibility === VISIBILITY.PERSONAL,
        previewFiles: getPreviewFiles({ content, files }),
        shortCode,
        plainText,
        searchShortCode: normalizeForSearch(shortCode),
        searchText: normalizeForSearch(plainText),
      };
    }
  )
);

const filteredRecords = computed(() => {
  if (!searchTerm.value) return records.value;

  return picoSearch(records.value, normalizedTerm.value, [
    { name: 'searchShortCode', weight: 1 },
    'searchText',
  ]);
});

const groupedRecords = computed(() => [
  ...filteredRecords.value.filter(record => record.isPersonal),
  ...filteredRecords.value.filter(record => !record.isPersonal),
]);

const exactMatchIndex = computed(() => {
  const term = normalizedTerm.value.toLowerCase();
  const index = groupedRecords.value.findIndex(
    record => record.searchShortCode.toLowerCase() === term
  );
  return Math.max(index, 0);
});

const items = computed(() =>
  groupedRecords.value.map(record => ({
    id: record.id,
    content: record.content,
    files: record.files,
    previewFiles: record.previewFiles,
    group: record.isPersonal
      ? t('CANNED_MGMT.TABS.PERSONAL')
      : t('CANNED_MGMT.TABS.SHARED'),
    label: `/${record.shortCode}`,
    title: highlightMatches(`/${record.shortCode}`),
    subtitle: highlightMatches(buildSnippet(record.plainText)),
  }))
);

const onSelect = item => emit('replace', item.content, item.files);

onMounted(() => store.dispatch('getCannedResponse'));
</script>

<template>
  <CaretAnchoredPicker
    v-model:search="searchQuery"
    :caret-position="caretPosition"
    :items="items"
    :default-selected-index="exactMatchIndex"
    :search-placeholder="t('COMBOBOX.SEARCH_PLACEHOLDER')"
    :is-loading="uiFlags.fetchingList"
    :empty-label="
      searchTerm
        ? t('COMBOBOX.EMPTY_SEARCH_RESULTS', { searchTerm })
        : t('COMBOBOX.EMPTY_STATE')
    "
    @select="onSelect"
    @close="emit('close')"
    @remove-trigger="emit('removeTrigger')"
  >
    <template #trailing="{ item }">
      <Icon
        v-if="item.previewFiles.some(file => !file.isBlocked)"
        icon="i-lucide-paperclip"
        class="flex-shrink-0 size-3.5 ms-auto text-n-slate-10"
      />
    </template>
    <template #preview="{ item, isStacked }">
      <div
        v-dompurify-html="formatMessage(resolveContent(item?.content || ''))"
        :dir="getTextDirection(resolveContent(item?.content || ''))"
        class="px-4 py-3 prose prose-bubble !max-w-none prose-a:text-n-brand"
      />
      <ul
        v-if="item?.previewFiles.length"
        class="sticky bottom-0 flex gap-1.5 px-4 py-2 m-0 list-none bg-n-alpha-3 backdrop-blur-sm"
        :class="
          isStacked
            ? 'overflow-x-auto no-scrollbar'
            : 'flex-wrap overflow-y-auto max-h-[calc(100%-4rem)]'
        "
      >
        <li
          v-for="file in item.previewFiles"
          :key="file.signed_id"
          class="flex items-center h-6 gap-1.5 px-2 rounded-md min-w-24 bg-n-alpha-2"
          :class="{ 'opacity-50': file.isBlocked }"
          :title="
            file.isBlocked
              ? t('CANNED_MGMT.PREVIEW.CHANGES.FILE_BLOCKED', {
                  fileName: file.filename,
                })
              : file.filename
          "
        >
          <Icon
            v-if="file.content_type.startsWith('image/')"
            icon="i-lucide-image"
            class="flex-shrink-0 size-3.5 text-n-slate-11"
          />
          <FileIcon
            v-else
            :file-type="getFileInfo(file.filename).type"
            class="flex-shrink-0 size-3.5"
          />
          <span
            class="truncate max-w-40 text-label-small text-n-slate-12"
            :class="{ 'line-through': file.isBlocked }"
          >
            {{ file.filename }}
          </span>
        </li>
      </ul>
    </template>
  </CaretAnchoredPicker>
</template>
