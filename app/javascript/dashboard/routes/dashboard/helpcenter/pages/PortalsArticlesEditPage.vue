<script setup>
import { ref, computed, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useEventListener, until } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useAlert, useTrack } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { PORTALS_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import {
  buildPortalArticleURL,
  ARTICLE_STATUSES,
} from 'dashboard/helper/portalHelper';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { rendersIdentically } from 'dashboard/helper/articleDiffHelper';
import ArticlesAPI from 'dashboard/api/helpCenter/articles';

import ArticleEditor from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleEditor.vue';

const route = useRoute();
const router = useRouter();
const store = useStore();
const { t } = useI18n();

const articleSlug = computed(() => route.params.articleSlug);
const portalSlug = computed(() => route.params.portalSlug);

const articleById = useMapGetter('articles/articleById');

const article = computed(() => articleById.value(articleSlug.value));

const portalBySlug = useMapGetter('portals/portalBySlug');

const portal = computed(() => portalBySlug.value(portalSlug.value));

const isUpdating = ref(false);
const isSaved = ref(false);
const hasNewerVersion = ref(false);
const articleEditorRef = ref(null);

const articleLink = computed(() => {
  const { slug: categorySlug, locale: categoryLocale } = article.value.category;
  const { slug: articleSlugValue } = article.value;
  const portalCustomDomain = portal.value?.custom_domain;
  return buildPortalArticleURL(
    portalSlug.value,
    categorySlug,
    categoryLocale,
    articleSlugValue,
    portalCustomDomain
  );
});

// On a published article, title/content edits stage into draft_* columns (kept
// off the live site). Anywhere else they save straight to the live record — and
// we drop any leftover draft (e.g. left behind when the card/bulk menu moved a
// published article to draft) so a later publish can't resurrect stale content.
const stageDraftFields = (values, targetArticle) => {
  if (targetArticle?.status !== ARTICLE_STATUSES.PUBLISHED) {
    const hasStaleDraft =
      targetArticle?.draftTitle != null || targetArticle?.draftContent != null;
    if (!hasStaleDraft) return values;
    // The editor is showing the staged draft, so promote both fields to the live
    // record (the field being autosaved wins) before dropping the drafts —
    // otherwise saving one field would snap the other back to the old live value.
    return {
      ...values,
      title: values.title ?? targetArticle.draftTitle ?? targetArticle.title,
      content:
        values.content ?? targetArticle.draftContent ?? targetArticle.content,
      draft_title: null,
      draft_content: null,
    };
  }

  const staged = { ...values };
  ['title', 'content'].forEach(field => {
    if (field in staged) {
      staged[`draft_${field}`] = staged[field];
      delete staged[field];
    }
  });

  // Clear the draft when it matches the live version (a revert, or a body edit
  // the renderer ignores like a blank line) so it doesn't leave a "pending
  // changes" badge with nothing to compare. The title is shown as raw escaped
  // text, so compare it exactly; only the body is Markdown, so compare its render.
  const liveTitle = targetArticle.title ?? '';
  const liveContent = targetArticle.content ?? '';
  const nextTitle = staged.draft_title ?? targetArticle.draftTitle ?? liveTitle;
  const nextContent =
    staged.draft_content ?? targetArticle.draftContent ?? liveContent;
  if (nextTitle === liveTitle && rendersIdentically(liveContent, nextContent)) {
    staged.draft_title = null;
    staged.draft_content = null;
  }

  return staged;
};

const editsHeldByRestoringArticle = ref({});
const isRestoring = computed(
  () => articleSlug.value in editsHeldByRestoringArticle.value
);

const updateArticle = async (
  { portalSlug: targetPortalSlug, articleId },
  changes
) => {
  isUpdating.value = true;
  try {
    await store.dispatch('articles/update', {
      portalSlug: targetPortalSlug,
      articleId,
      ...changes,
    });
    isSaved.value = true;
  } catch (error) {
    const errorMessage =
      error?.message || t('HELP_CENTER.EDIT_ARTICLE_PAGE.API.ERROR');
    useAlert(errorMessage);
  } finally {
    setTimeout(() => {
      isUpdating.value = false;
      isSaved.value = true;
    }, 1500);
  }
};

const saveArticle = ({ ...values }) => {
  if (isRestoring.value) {
    const heldEdits = editsHeldByRestoringArticle.value;
    heldEdits[articleSlug.value] = {
      ...heldEdits[articleSlug.value],
      ...values,
    };
    return;
  }
  updateArticle(
    { portalSlug: portalSlug.value, articleId: articleSlug.value },
    stageDraftFields(values, article.value)
  );
};

const isCategoryArticles = computed(() => {
  return (
    route.name === 'portals_categories_articles_index' ||
    route.name === 'portals_categories_articles_edit' ||
    route.name === 'portals_categories_index'
  );
});

const goBackToArticles = () => {
  const { tab, categorySlug, locale } = route.params;
  if (isCategoryArticles.value) {
    router.push({
      name: 'portals_categories_articles_index',
      params: { categorySlug, locale },
      query: route.query,
    });
  } else {
    router.push({
      name: 'portals_articles_index',
      params: { tab, categorySlug, locale },
      query: route.query,
    });
  }
};

const fetchArticleDetails = () => {
  store.dispatch('articles/show', {
    id: articleSlug.value,
    portalSlug: portalSlug.value,
  });
};

// Compare without touching the store, which can reseed the editor early.
// updated_at has second precision and skips draft autosaves, hence the text
// fields. Wait for our own save to settle, or it would read as a remote edit.
const checkForNewerVersion = async () => {
  if (document.visibilityState !== 'visible') return;
  if (!article.value?.id) return;
  await until(isUpdating).toBe(false);
  const { data } = await ArticlesAPI.getArticle({
    id: articleSlug,
    portalSlug,
  }).catch(() => ({}));
  // A failed check (e.g. still offline on wake) runs again on reconnect.
  if (!data) return;
  const { title, content, draft_title, draft_content, updated_at } =
    data.payload;
  const current = article.value;
  if (
    title !== current.title ||
    content !== current.content ||
    draft_title !== current.draftTitle ||
    draft_content !== current.draftContent ||
    updated_at !== current.updatedAt
  ) {
    hasNewerVersion.value = true;
  }
};

const loadLatestVersion = async () => {
  const articleId = await store.dispatch('articles/show', {
    id: articleSlug,
    portalSlug,
  });
  if (!articleId) {
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.NEWER_VERSION.LOAD_ERROR'));
    return;
  }
  articleEditorRef.value.syncLocalState();
  hasNewerVersion.value = false;
};

const restoreVersion = async versionId => {
  const target = { portalSlug: portalSlug.value, articleId: articleSlug.value };
  const articleBeforeRestore = { ...article.value };
  editsHeldByRestoringArticle.value[target.articleId] = {};
  let restored = false;
  try {
    await store.dispatch('articles/restoreVersion', { ...target, versionId });
    restored = true;
    if (articleSlug.value === target.articleId) {
      articleEditorRef.value.syncLocalState();
    }
    useAlert(
      t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.RESTORE_SUCCESS')
    );
  } catch (error) {
    useAlert(
      error?.message ||
        t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.RESTORE_ERROR')
    );
  }
  const heldEdits = editsHeldByRestoringArticle.value[target.articleId];
  delete editsHeldByRestoringArticle.value[target.articleId];
  if (!Object.keys(heldEdits).length) return;
  if (!restored) {
    updateArticle(target, stageDraftFields(heldEdits, articleBeforeRestore));
    return;
  }
  const { title, content, ...metadataEdits } = heldEdits;
  if (Object.keys(metadataEdits).length) updateArticle(target, metadataEdits);
};

useEventListener(document, 'visibilitychange', checkForNewerVersion);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, checkForNewerVersion);

const previewArticle = async () => {
  const id = articleSlug.value;
  const portalId = portalSlug.value;
  const status = article.value.status;
  const previewUrl = new URL(articleLink.value);

  // Open during the click so a slow token request cannot trigger popup blocking.
  const previewTab = window.open('about:blank', '_blank');
  if (!previewTab) {
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.PREVIEW_POPUP_BLOCKED'));
    return;
  }

  previewTab.opener = null;

  try {
    if (status !== ARTICLE_STATUSES.PUBLISHED) {
      const { data } = await ArticlesAPI.getPreviewToken({
        id,
        portalSlug: portalId,
      });
      previewUrl.searchParams.set('preview_token', data.preview_token);
    }

    previewTab.location.replace(previewUrl.toString());
    useTrack(PORTALS_EVENTS.PREVIEW_ARTICLE, { status });
  } catch {
    previewTab.close();
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.PREVIEW_ERROR'));
  }
};

watch([articleSlug, portalSlug], fetchArticleDetails, { immediate: true });
</script>

<template>
  <ArticleEditor
    ref="articleEditorRef"
    :has-newer-version="hasNewerVersion"
    :article="article"
    :is-updating="isUpdating"
    :is-saved="isSaved"
    :is-restoring="isRestoring"
    @save-article="saveArticle"
    @preview-article="previewArticle"
    @go-back="goBackToArticles"
    @reload-article="loadLatestVersion"
    @restore-version="restoreVersion"
  />
</template>
