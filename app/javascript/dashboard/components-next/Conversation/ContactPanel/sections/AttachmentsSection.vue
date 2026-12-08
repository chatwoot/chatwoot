<script setup>
import { computed, ref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import {
  MEDIA_TYPES,
  NON_FILE_TYPES,
} from 'dashboard/components-next/message/constants';

import Button from 'dashboard/components-next/button/Button.vue';
import Media from 'dashboard/components-next/SharedAttachments/Media.vue';
import Files from 'dashboard/components-next/SharedAttachments/Files.vue';
import GalleryView from 'dashboard/components/widgets/conversation/components/GalleryView.vue';
import PanelSection from '../PanelSection.vue';
import CollapseTransition from '../CollapseTransition.vue';
import RowsSkeleton from '../RowsSkeleton.vue';
import { FILES_PEEK_LIMIT, MEDIA_PEEK_LIMIT } from '../constants';

const allAttachments = useMapGetter('getSelectedChatAttachments');
const isLoaded = useMapGetter('getSelectedChatAttachmentsLoaded');

const sharedAttachments = computed(() =>
  allAttachments.value.filter(attachment => attachment.data_url)
);
const mediaAttachments = computed(() =>
  sharedAttachments.value
    .filter(attachment => MEDIA_TYPES.includes(attachment.file_type))
    .sort((a, b) => (b.created_at || 0) - (a.created_at || 0))
);
const fileCount = computed(
  () =>
    sharedAttachments.value.filter(
      attachment =>
        !MEDIA_TYPES.includes(attachment.file_type) &&
        !NON_FILE_TYPES.includes(attachment.file_type)
    ).length
);
const mediaCount = computed(() => mediaAttachments.value.length);
const totalCount = computed(() => mediaCount.value + fileCount.value);

const showAll = ref(false);
const selectedMedia = ref(null);

const showFiles = computed(() => showAll.value || !mediaCount.value);
const hasMore = computed(() =>
  mediaCount.value
    ? mediaCount.value > MEDIA_PEEK_LIMIT || fileCount.value > 0
    : fileCount.value > FILES_PEEK_LIMIT
);

const openFile = attachment => {
  window.open(attachment.data_url, '_blank', 'noopener,noreferrer');
};
</script>

<template>
  <PanelSection
    :title="$t('CONVERSATION_SIDEBAR.ACCORDION.SHARED_FILES')"
    :count="totalCount || null"
  >
    <RowsSkeleton v-if="!isLoaded" :rows="1" />
    <p v-else-if="!totalCount" class="py-1 mb-0 text-sm text-n-slate-10">
      {{ $t('CONVERSATION_SIDEBAR.SHARED_FILES.EMPTY') }}
    </p>
    <div v-else class="flex flex-col">
      <div v-if="mediaCount" class="pt-1">
        <Media
          v-model:show-all="showAll"
          :attachments="allAttachments"
          :peek-limit="MEDIA_PEEK_LIMIT"
          compact
          @select="selectedMedia = $event"
        />
      </div>
      <CollapseTransition :is-open="showFiles">
        <div v-if="fileCount" class="pt-2 -mx-2">
          <Files
            v-model:show-all="showAll"
            :attachments="allAttachments"
            :peek-limit="mediaCount ? 0 : FILES_PEEK_LIMIT"
            compact
            @select="openFile"
          />
        </div>
      </CollapseTransition>
      <Button
        v-if="hasMore"
        link
        slate
        xs
        :icon="showAll ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        class="self-start mt-2"
        :label="
          showAll
            ? $t('CONVERSATION_SIDEBAR.PANEL.SHOW_LESS')
            : $t('CONVERSATION_SIDEBAR.PANEL.ALL_ATTACHMENTS', {
                count: totalCount,
              })
        "
        @click="showAll = !showAll"
      />
    </div>
    <GalleryView
      v-if="selectedMedia"
      show
      :attachment="selectedMedia"
      :all-attachments="mediaAttachments"
      auto-play
      @update:show="selectedMedia = null"
      @close="selectedMedia = null"
    />
  </PanelSection>
</template>
