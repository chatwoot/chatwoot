import { ref, computed, watch, onBeforeUnmount } from 'vue';
import { useMapGetter } from 'dashboard/composables/store.js';
import { useAccount } from 'dashboard/composables/useAccount';
import { useTrack } from 'dashboard/composables';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { CAPTAIN_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import wootConstants from 'dashboard/constants/globals';
import TasksAPI from 'dashboard/api/captain/tasks';
import { createReplySuggestionWaiter } from 'dashboard/composables/captain/waitForReplySuggestion';

export const REPLY_DRAFT_ACTION = 'reply_draft';

const handledCustomerMessageIds = new Set();

export function useReplyDraft() {
  const { isCloudFeatureEnabled } = useAccount();
  const currentChat = useMapGetter('getSelectedChat');

  const draft = ref(null);
  let abortController = null;
  let shownCustomerMessageId = null;

  const conversationId = computed(() => currentChat.value?.id);

  const isEnabled = computed(
    () =>
      isCloudFeatureEnabled(FEATURE_FLAGS.CAPTAIN_TASKS) &&
      isCloudFeatureEnabled(FEATURE_FLAGS.CAPTAIN_AGENT_REPLY_DRAFT)
  );

  const waitingCustomerMessageId = computed(() => {
    const { status, messages = [] } = currentChat.value || {};
    if (status !== wootConstants.STATUS_TYPE.OPEN) return null;

    const lastMessage = messages.findLast(
      message =>
        !message.private &&
        [MESSAGE_TYPE.INCOMING, MESSAGE_TYPE.OUTGOING].includes(
          message.message_type
        )
    );
    return lastMessage?.message_type === MESSAGE_TYPE.INCOMING
      ? lastMessage.id
      : null;
  });

  const requestDraft = async () => {
    abortController?.abort();
    draft.value = null;

    const customerMessageId = waitingCustomerMessageId.value;
    if (
      !customerMessageId ||
      handledCustomerMessageIds.has(customerMessageId) ||
      !isEnabled.value
    ) {
      return;
    }

    const controller = new AbortController();
    abortController = controller;
    const waiter = createReplySuggestionWaiter({
      conversationId: conversationId.value,
      signal: controller.signal,
    });

    try {
      const { data } = await TasksAPI.replyDraft(
        conversationId.value,
        controller.signal
      );
      const result = data.request_id
        ? await waiter.waitFor(data.request_id)
        : data;
      if (controller.signal.aborted || !result.message) return;

      draft.value = {
        content: result.message,
        agentNote: result.note_for_agent || '',
        followUpContext: result.follow_up_context || null,
        customerMessageId,
      };
    } catch (error) {
      draft.value = null;
    } finally {
      waiter.dispose();
    }
  };

  watch([conversationId, waitingCustomerMessageId], requestDraft, {
    immediate: true,
  });

  onBeforeUnmount(() => abortController?.abort());

  const trackShown = surface => {
    if (
      !draft.value ||
      shownCustomerMessageId === draft.value.customerMessageId
    ) {
      return;
    }
    shownCustomerMessageId = draft.value.customerMessageId;
    useTrack(CAPTAIN_EVENTS.REPLY_DRAFT_SHOWN, {
      conversationId: conversationId.value,
      surface,
    });
  };

  const markHandled = customerMessageId => {
    handledCustomerMessageIds.add(customerMessageId);
    if (draft.value?.customerMessageId === customerMessageId) {
      draft.value = null;
    }
    TasksAPI.dismissReplyDraft(conversationId.value, customerMessageId).catch(
      () => {}
    );
  };

  const take = () => {
    const current = draft.value;
    markHandled(current.customerMessageId);
    return current;
  };

  const apply = method => {
    useTrack(CAPTAIN_EVENTS.REPLY_DRAFT_APPLIED, {
      conversationId: conversationId.value,
      method,
    });
    return take().content;
  };

  const dismiss = () => {
    useTrack(CAPTAIN_EVENTS.REPLY_DRAFT_DISMISSED, {
      conversationId: conversationId.value,
    });
    take();
  };

  return { draft, trackShown, markHandled, apply, dismiss };
}
