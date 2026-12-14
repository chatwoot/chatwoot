<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { dateFormat, dynamicTime } from 'shared/helpers/timeHelper';
import { rendersIdentically } from 'dashboard/helper/articleDiffHelper';
import { ARTICLE_STATUSES } from 'dashboard/helper/portalHelper';
import ArticlesAPI from 'dashboard/api/helpCenter/articles';
import { useArticleVersionHistory } from 'dashboard/composables/useArticleVersionHistory';

import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import ArticleVersionHistoryPaywall from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleVersionHistoryPaywall.vue';
import ArticleDiffContent from 'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleDiffContent.vue';

const props = defineProps({
  article: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['restore']);

const VERSION_DATE_FORMAT = 'MMM d, yyyy, h:mm a';
const VERSION_ROW_FORMAT = 'MMM d, h:mm a';
const VERSION_GROUP_FORMAT = 'MMMM yyyy';

const { t } = useI18n();
const route = useRoute();
const { showPaywall } = useArticleVersionHistory();

const panelRef = ref(null);
const versions = ref([]);
const isLoadingVersions = ref(false);
const selectedVersion = ref(null);
const requestedVersionId = ref(null);
const isLoadingVersion = ref(false);

const liveTitle = computed(() => props.article?.title ?? '');
const liveContent = computed(() => props.article?.content ?? '');

const requestParams = () => ({
  portalSlug: route.params.portalSlug,
  articleId: props.article.id,
});

const loadVersions = async () => {
  isLoadingVersions.value = true;
  try {
    const { data } = await ArticlesAPI.getVersions(requestParams());
    versions.value = data.payload;
  } catch {
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.LOAD_ERROR'));
  } finally {
    isLoadingVersions.value = false;
  }
};

const open = () => {
  requestedVersionId.value = null;
  selectedVersion.value = null;
  versions.value = [];
  panelRef.value?.open();
  if (showPaywall.value) return;
  loadVersions();
};

const close = () => panelRef.value?.close();

defineExpose({ open, close });

const selectVersion = async version => {
  requestedVersionId.value = version.id;
  isLoadingVersion.value = true;
  try {
    const { data } = await ArticlesAPI.getVersion({
      ...requestParams(),
      versionId: version.id,
    });
    if (requestedVersionId.value === version.id) {
      selectedVersion.value = data.payload;
    }
  } catch {
    useAlert(t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.LOAD_ERROR'));
  } finally {
    isLoadingVersion.value = false;
  }
};

const showVersionList = () => {
  selectedVersion.value = null;
};

const formatVersionDate = version =>
  dateFormat(version.created_at, VERSION_DATE_FORMAT);

const formatVersionRowDate = version =>
  dateFormat(version.created_at, VERSION_ROW_FORMAT);

const publisherName = version =>
  version.user?.available_name || version.user?.name;

const publisherLabel = version =>
  publisherName(version) ||
  t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.SAVED_BEFORE_HISTORY');

const versionMeta = version =>
  t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.VERSION_META', {
    name: publisherLabel(version),
    title: version.title,
  });

const versionGroups = computed(() =>
  versions.value.reduce((groups, version) => {
    const label = dateFormat(version.created_at, VERSION_GROUP_FORMAT);
    const lastGroup = groups[groups.length - 1];
    if (lastGroup?.label === label) {
      lastGroup.versions.push(version);
    } else {
      groups.push({ label, versions: [version] });
    }
    return groups;
  }, [])
);

const isCurrentVersion = version =>
  version.id === versions.value[0]?.id &&
  props.article?.status === ARTICLE_STATUSES.PUBLISHED;

const hasPendingChanges = computed(
  () => props.article?.draftTitle != null || props.article?.draftContent != null
);

const matchesLive = computed(
  () =>
    selectedVersion.value.title === liveTitle.value &&
    rendersIdentically(selectedVersion.value.content, liveContent.value)
);

const matchesEditor = computed(() => {
  const editorTitle = props.article?.draftTitle ?? liveTitle.value;
  const editorContent = props.article?.draftContent ?? liveContent.value;
  return (
    selectedVersion.value.title === editorTitle &&
    rendersIdentically(selectedVersion.value.content, editorContent)
  );
});

const restoreSelectedVersion = () => {
  emit('restore', selectedVersion.value.id);
};
</script>

<template>
  <SidePanel
    ref="panelRef"
    width="lg"
    :title="t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.TITLE')"
  >
    <ArticleVersionHistoryPaywall v-if="showPaywall" />

    <div
      v-else-if="isLoadingVersions || isLoadingVersion"
      class="flex justify-center py-10"
    >
      <Spinner />
    </div>

    <div v-else-if="selectedVersion" class="flex flex-col gap-5">
      <div class="flex flex-col items-start gap-3">
        <Button
          :label="
            t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.ALL_VERSIONS')
          "
          icon="i-lucide-chevron-left"
          variant="link"
          color="slate"
          size="sm"
          @click="showVersionList"
        />
        <div class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ formatVersionDate(selectedVersion) }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{
              publisherName(selectedVersion)
                ? t(
                    'HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.PUBLISHED_BY',
                    {
                      name: publisherName(selectedVersion),
                    }
                  )
                : publisherLabel(selectedVersion)
            }}
          </span>
        </div>
      </div>

      <p v-if="matchesLive" class="mb-0 text-sm text-n-slate-11">
        {{ t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.SAME_AS_LIVE') }}
      </p>
      <template v-else>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.DIFF_HINT') }}
        </p>
        <ArticleDiffContent
          :from-title="liveTitle"
          :from-content="liveContent"
          :to-title="selectedVersion.title ?? ''"
          :to-content="selectedVersion.content ?? ''"
        />
      </template>
    </div>

    <p
      v-else-if="!versions.length"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.EMPTY') }}
    </p>

    <div v-else class="flex flex-col gap-4 -mx-3">
      <section
        v-for="group in versionGroups"
        :key="group.label"
        class="flex flex-col gap-1"
      >
        <h4 class="px-3 mb-0 text-label-small text-n-slate-10">
          {{ group.label }}
        </h4>
        <ul class="flex flex-col gap-1 p-0 m-0 list-none">
          <li v-for="version in group.versions" :key="version.id">
            <button
              type="button"
              class="flex items-center w-full gap-3 px-3 py-2.5 text-start transition-colors rounded-lg hover:bg-n-alpha-1"
              @click="selectVersion(version)"
            >
              <Avatar
                v-if="publisherName(version)"
                :name="publisherName(version)"
                :src="version.user?.thumbnail"
                :size="24"
                rounded-full
              />
              <span
                v-else
                class="flex items-center justify-center rounded-full size-6 shrink-0 bg-n-alpha-2"
              >
                <span class="i-lucide-history size-3.5 text-n-slate-11" />
              </span>
              <span class="flex flex-col flex-1 min-w-0">
                <span class="flex items-center gap-2">
                  <span class="text-sm font-medium truncate text-n-slate-12">
                    {{ formatVersionRowDate(version) }}
                  </span>
                  <span
                    v-if="isCurrentVersion(version)"
                    class="px-1.5 text-xs font-medium rounded-md shrink-0 bg-n-alpha-2 text-n-teal-11"
                  >
                    {{
                      t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.CURRENT')
                    }}
                  </span>
                </span>
                <span class="text-xs truncate text-n-slate-11">
                  {{ versionMeta(version) }}
                </span>
              </span>
              <span class="text-xs shrink-0 text-n-slate-10">
                {{ dynamicTime(version.created_at) }}
              </span>
              <span
                class="i-lucide-chevron-right size-4 shrink-0 text-n-slate-10"
              />
            </button>
          </li>
        </ul>
      </section>
    </div>

    <template v-if="selectedVersion && !isLoadingVersion" #footer>
      <div class="flex items-center justify-between gap-4">
        <p class="mb-0 text-xs text-n-slate-11">
          {{
            hasPendingChanges
              ? t(
                  'HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.REPLACES_DRAFT'
                )
              : t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.RESTORE_HINT')
          }}
        </p>
        <Button
          :label="t('HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.RESTORE')"
          icon="i-lucide-history"
          size="sm"
          class="shrink-0"
          :disabled="matchesEditor"
          @click="restoreSelectedVersion"
        />
      </div>
    </template>
  </SidePanel>
</template>
