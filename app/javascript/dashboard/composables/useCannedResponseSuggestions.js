import { computed, ref } from 'vue';
import ConversationAPI from 'dashboard/api/conversations';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { getTranscriptKey } from './useConversationSuggestions';

// Shared across mounts: the canned response picker unmounts every time it
// closes, and the next `/` must not ask Captain again.
const results = ref({});

/**
 * Canned responses Captain suggests for a conversation, fetched once per
 * transcript. Only the latest transcript of each conversation is kept. A
 * failed request counts as no suggestions, so the picker never waits on it.
 * @param {import('vue').Ref<Object>} conversation
 */
export function useCannedResponseSuggestions(conversation) {
  const { isCloudFeatureEnabled } = useAccount();

  const suggestedIds = computed(() => {
    const result = results.value[conversation.value?.id];
    return result?.key === getTranscriptKey(conversation.value)
      ? result.ids
      : undefined;
  });

  const fetchSuggestions = async () => {
    const { id } = conversation.value || {};
    const key = getTranscriptKey(conversation.value);
    const isEnabled = isCloudFeatureEnabled(FEATURE_FLAGS.CAPTAIN_CLASSIFIER);
    if (!id || !isEnabled || results.value[id]?.key === key) return;

    results.value[id] = { key, ids: undefined };
    let ids = [];
    try {
      const { data } = await ConversationAPI.getSuggestions(
        id,
        'canned_responses'
      );
      ids = data.canned_responses.map(response => response.id);
    } catch {
      // The picker falls back to its normal list
    }
    if (results.value[id]?.key === key) results.value[id] = { key, ids };
  };

  return { suggestedIds, fetchSuggestions };
}
