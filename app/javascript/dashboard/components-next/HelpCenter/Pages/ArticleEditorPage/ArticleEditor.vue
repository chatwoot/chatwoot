<script setup>
import { ref, computed, watch, onBeforeUnmount, useTemplateRef } from 'vue';
import { useTimeoutFn } from '@vueuse/core';
import { onBeforeRouteLeave } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store.js';
import { ARTICLE_EDITOR_MENU_OPTIONS } from 'dashboard/constants/editor';

import HelpCenterLayout from 'dashboard/components-next/HelpCenter/HelpCenterLayout.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import FullEditor from 'dashboard/components/widgets/WootWriter/FullEditor.vue';
import ArticleEditorHeader from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleEditorHeader.vue';
import ArticleEditorControls from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleEditorControls.vue';
import ArticleDiffPanel from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleDiffPanel.vue';
import ArticleVersionHistoryPanel from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleVersionHistoryPanel.vue';

const props = defineProps({
  article: {
    type: Object,
    default: () => ({}),
  },
  isUpdating: {
    type: Boolean,
    default: false,
  },
  isSaved: {
    type: Boolean,
    default: false,
  },
  hasNewerVersion: {
    type: Boolean,
    default: false,
  },
  isRestoring: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'saveArticle',
  'goBack',
  'setAuthor',
  'setCategory',
  'previewArticle',
  'createArticle',
  'reloadArticle',
  'restoreVersion',
]);

const { t } = useI18n();

const isNewArticle = computed(() => !props.article?.id);

// Prefer the draft; `??` keeps a deliberately-cleared empty string instead of
// falling back to the live value.
const effectiveTitle = () =>
  props.article?.draftTitle ?? props.article?.title ?? '';
const effectiveContent = () =>
  props.article?.draftContent ?? props.article?.content ?? '';

const hasPendingChanges = computed(
  () => props.article?.draftTitle != null || props.article?.draftContent != null
);

const localTitle = ref(effectiveTitle());
const localContent = ref(effectiveContent());

const diffPanelRef = ref(null);
const historyPanelRef = ref(null);
const editorRef = useTemplateRef('editorRef');

const articleUiFlags = useMapGetter('articles/uiFlags');

const hasPendingUploads = () => !!editorRef.value?.hasPendingUploads();

// Files picked between the create dispatch and its redirect would die with
// this editor instance; hold them off for that window.
const uploadsBlockedMessage = computed(() => {
  if (isNewArticle.value && props.isUpdating) {
    return t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.CREATE_IN_PROGRESS');
  }
  if (props.isRestoring) {
    return t(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.RESTORE_IN_PROGRESS'
    );
  }
  return '';
});

onBeforeRouteLeave(() => {
  // Always let the post-create redirect through: blocking it strands a "new"
  // page whose article already exists, and the next blur would duplicate it.
  if (isNewArticle.value && props.isUpdating) return true;
  if (!hasPendingUploads()) return true;
  useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.UPLOAD_IN_PROGRESS'));
  return false;
});

// Autosave 500ms after the last edit. It sends both title and content so an
// edit to one never drops a recent edit to the other. `stop` cancels a queued
// save; `isPending` tells the header to wait before allowing a publish.
const {
  isPending: isSaving,
  start: debouncedSave,
  stop: cancelSave,
} = useTimeoutFn(
  () =>
    emit('saveArticle', {
      title: localTitle.value,
      content: localContent.value,
    }),
  500,
  { immediate: false }
);

// Definitive reseeds bump the id so the editor reloads instead of guessing echoes.
const editorResets = ref(0);

const syncLocalState = () => {
  cancelSave();
  localTitle.value = effectiveTitle();
  localContent.value = effectiveContent();
  editorResets.value += 1;
};

const editorSessionId = computed(
  () => `${props.article?.id || 'new'}-${editorResets.value}`
);

// Reseed on article switch or once a draft is published/discarded; close the
// diff panel in the latter case since there's nothing left to compare.
watch(
  [() => props.article?.id, hasPendingChanges],
  ([id, pending], [prevId, prevPending]) => {
    if ((id && id !== prevId) || (prevPending && !pending)) syncLocalState();
    if (prevPending && !pending) diffPanelRef.value?.close();
  }
);

// A new article has no id to save to yet, so hand every edit to the page right
// away; a debounced save would die with this editor when the create redirects.
const scheduleSave = () => {
  if (isNewArticle.value) {
    emit('saveArticle', {
      title: localTitle.value,
      content: localContent.value,
    });
    return;
  }
  debouncedSave();
};

// A create blocked by uploads re-runs on the next content change once they
// settle — upload completion and card removal both land here as doc changes.
const pendingCreate = ref(false);

const retryPendingCreate = () => {
  if (
    !isNewArticle.value ||
    props.isUpdating ||
    !pendingCreate.value ||
    hasPendingUploads()
  )
    return;
  pendingCreate.value = false;
  if (!localTitle.value.trim()) return;
  emit('createArticle', {
    title: localTitle.value,
    content: localContent.value,
  });
};

// Flush a queued save on unmount so leaving the editor doesn't drop the last edit.
onBeforeUnmount(() => {
  if (isNewArticle.value || !isSaving.value) return;
  cancelSave();
  emit('saveArticle', {
    title: localTitle.value,
    content: localContent.value,
  });
});

const articleTitle = computed({
  get: () => localTitle.value,
  set: value => {
    localTitle.value = value;
    scheduleSave();
  },
});

const articleContent = computed({
  get: () => localContent.value,
  set: content => {
    localContent.value = content;
    retryPendingCreate();
    scheduleSave();
  },
});

const onClickGoBack = () => {
  emit('goBack');
};

const setAuthorId = authorId => {
  emit('setAuthor', authorId);
};

const setCategoryId = categoryId => {
  emit('setCategory', categoryId);
};

const previewArticle = () => {
  emit('previewArticle');
};

// Drop the queued save first, or it can land during the fetch and overwrite the newer version being loaded.
const reloadArticle = () => {
  cancelSave();
  emit('reloadArticle');
};

const restoreVersion = versionId => {
  const isPublishingOrDiscarding = articleUiFlags.value(
    props.article.id
  ).isUpdating;
  if (isSaving.value || props.isUpdating || isPublishingOrDiscarding) {
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.SAVE_IN_PROGRESS'));
    return;
  }
  if (hasPendingUploads()) {
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.UPLOAD_IN_PROGRESS'));
    return;
  }
  historyPanelRef.value?.close();
  emit('restoreVersion', versionId);
};

const handleCreateArticle = event => {
  if (!isNewArticle.value || props.isUpdating) return;
  const title = event?.target?.value || '';
  if (!title.trim()) return;
  // Creating navigates to the edit route, which would unmount mid-upload.
  if (hasPendingUploads()) {
    pendingCreate.value = true;
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.UPLOAD_IN_PROGRESS'));
    return;
  }
  pendingCreate.value = false;
  emit('createArticle', { title, content: localContent.value });
};

defineExpose({ syncLocalState });
</script>

<template>
  <HelpCenterLayout :show-header-title="false" :show-pagination-footer="false">
    <template #header-actions>
      <ArticleEditorHeader
        :is-updating="isUpdating"
        :is-saved="isSaved"
        :status="article.status"
        :article-id="article.id"
        :pending-changes="hasPendingChanges"
        :is-saving="isSaving"
        :has-pending-uploads="hasPendingUploads"
        :has-newer-version="hasNewerVersion"
        @go-back="onClickGoBack"
        @preview-article="previewArticle"
        @show-diff="diffPanelRef?.open()"
        @show-history="historyPanelRef?.open()"
        @reload-article="reloadArticle"
      />
      <ArticleDiffPanel ref="diffPanelRef" :article="article" />
      <ArticleVersionHistoryPanel
        ref="historyPanelRef"
        :article="article"
        @restore="restoreVersion"
      />
    </template>
    <template #content>
      <div class="flex flex-col gap-3 pl-4 mb-3 rtl:pr-3 rtl:pl-0">
        <TextArea
          v-model="articleTitle"
          auto-height
          min-height="4rem"
          custom-text-area-class="!text-[32px] !leading-[48px] !font-medium !tracking-[0.2px]"
          custom-text-area-wrapper-class="border-0 !bg-transparent dark:!bg-transparent !py-0 !px-0"
          placeholder="Title"
          :autofocus="isNewArticle"
          @blur="handleCreateArticle"
        />
        <ArticleEditorControls
          :article="article"
          @save-article="values => emit('saveArticle', values)"
          @set-author="setAuthorId"
          @set-category="setCategoryId"
          @preview-article="previewArticle"
        />
      </div>
      <FullEditor
        ref="editorRef"
        v-model="articleContent"
        :editor-id="editorSessionId"
        class="py-0 pb-10 pl-4 rtl:pr-4 rtl:pl-0 h-fit"
        :placeholder="
          t('HELP_CENTER.EDIT_ARTICLE_PAGE.EDIT_ARTICLE.EDITOR_PLACEHOLDER')
        "
        :enabled-menu-options="ARTICLE_EDITOR_MENU_OPTIONS"
        :uploads-blocked-message="uploadsBlockedMessage"
        :autofocus="!isNewArticle"
      />
    </template>
  </HelpCenterLayout>
</template>

<style lang="scss" scoped>
:deep(.ProseMirror .empty-node::before) {
  @apply text-n-slate-10 text-base;
}

:deep(.ProseMirror-menubar-wrapper) {
  .ProseMirror-woot-style {
    @apply min-h-[15rem] max-h-full;
  }
}

:deep(.ProseMirror-menubar) {
  display: none; // Hide by default
}

:deep(.editor-root .has-selection) {
  .ProseMirror-menubar:not(:has(*)) {
    display: none !important;
  }

  .ProseMirror-menubar {
    @apply rounded-lg !px-3 !py-1.5 z-50 bg-n-background items-center gap-4 ml-0 mb-0 shadow-md outline outline-1 outline-n-weak;
    display: flex;
    top: var(--selection-top, auto) !important;
    left: var(--selection-left, 0) !important;
    width: fit-content !important;
    position: absolute !important;

    .ProseMirror-menuitem {
      @apply ltr:mr-0 rtl:ml-0 size-4 flex items-center;

      .ProseMirror-icon {
        @apply p-0.5 flex-shrink-0 ltr:mr-2 rtl:ml-2;
      }
    }

    .ProseMirror-menu-active {
      @apply bg-n-slate-3;
    }
  }
}
</style>
