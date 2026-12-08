<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert, useTrack } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import LinearAPI from 'dashboard/api/integrations/linear';
import { LINEAR_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import { parseLinearAPIErrorResponse } from 'dashboard/store/utils/api';

import Button from 'dashboard/components-next/button/Button.vue';
import CreateOrLinkIssue from 'dashboard/components/widgets/conversation/linear/CreateOrLinkIssue.vue';
import LinearIssueItem from 'dashboard/components/widgets/conversation/linear/LinearIssueItem.vue';
import LinearSetupCTA from 'dashboard/components/widgets/conversation/linear/LinearSetupCTA.vue';
import PanelSection from '../PanelSection.vue';
import RowsSkeleton from '../RowsSkeleton.vue';
import { useSidebarConversation } from '../useSidebarConversation';

const props = defineProps({
  isConnected: { type: Boolean, default: false },
});

const { t } = useI18n();
const { currentChat, conversationId } = useSidebarConversation();
const accountId = useMapGetter('getCurrentAccountId');

const linkedIssues = ref([]);
const isLoading = ref(false);
const showLinkModal = ref(false);

const issueCount = computed(() => linkedIssues.value.length);

const loadLinkedIssues = async () => {
  linkedIssues.value = [];
  if (!props.isConnected || !conversationId.value) return;

  isLoading.value = true;
  try {
    const { data } = await LinearAPI.getLinkedIssue(conversationId.value);
    linkedIssues.value = data || [];
  } catch (error) {
    linkedIssues.value = [];
  } finally {
    isLoading.value = false;
  }
};

const unlinkIssue = async (linkId, issueIdentifier) => {
  try {
    await LinearAPI.unlinkIssue(linkId, issueIdentifier, conversationId.value);
    useTrack(LINEAR_EVENTS.UNLINK_ISSUE);
    linkedIssues.value = linkedIssues.value.filter(
      issue => issue.id !== linkId
    );
    useAlert(t('INTEGRATION_SETTINGS.LINEAR.UNLINK.SUCCESS'));
  } catch (error) {
    useAlert(
      parseLinearAPIErrorResponse(
        error,
        t('INTEGRATION_SETTINGS.LINEAR.UNLINK.ERROR')
      )
    );
  }
};

const closeLinkModal = () => {
  showLinkModal.value = false;
  loadLinkedIssues();
};

watch([conversationId, () => props.isConnected], loadLinkedIssues, {
  immediate: true,
});
</script>

<template>
  <PanelSection
    :title="$t('CONVERSATION_SIDEBAR.PANEL.SECTIONS.LINEAR_ISSUES')"
    :count="issueCount || null"
  >
    <template v-if="isConnected" #action>
      <Button
        ghost
        xs
        icon="i-lucide-link"
        :label="$t('CONVERSATION_SIDEBAR.PANEL.LINK_ISSUE')"
        @click="showLinkModal = true"
      />
    </template>

    <LinearSetupCTA v-if="!isConnected" class="-mx-3" />
    <RowsSkeleton v-else-if="isLoading" :rows="1" />
    <p v-else-if="!issueCount" class="py-1 mb-0 text-sm text-n-slate-10">
      {{ $t('INTEGRATION_SETTINGS.LINEAR.NO_LINKED_ISSUES') }}
    </p>
    <div v-else class="flex flex-col gap-2 pt-1">
      <LinearIssueItem
        v-for="linkedIssue in linkedIssues"
        :key="linkedIssue.id"
        class="p-3 border rounded-xl border-n-weak"
        :linked-issue="linkedIssue"
        @unlink-issue="unlinkIssue"
      />
    </div>

    <woot-modal
      v-model:show="showLinkModal"
      :on-close="closeLinkModal"
      :close-on-backdrop-click="false"
      class="!items-start [&>div]:!top-12 [&>div]:sticky"
    >
      <CreateOrLinkIssue
        :conversation="currentChat"
        :account-id="accountId"
        @close="closeLinkModal"
      />
    </woot-modal>
  </PanelSection>
</template>
