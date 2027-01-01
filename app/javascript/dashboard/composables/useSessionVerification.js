import { computed, toValue } from 'vue';
import { useInbox } from 'dashboard/composables/useInbox';

/**
 * Tells whether the visitor in a web widget conversation passed identity validation.
 * Only web widget sessions carry the flag. Other channels identify the contact themselves.
 * @param {Object|import('vue').Ref<Object>} chat - The conversation
 * @returns {{ isUnverifiedSession: import('vue').ComputedRef<boolean> }}
 */
export const useSessionVerification = chat => {
  const { isAWebWidgetInbox } = useInbox();

  const isUnverifiedSession = computed(
    () => isAWebWidgetInbox.value && !toValue(chat)?.meta?.hmac_verified
  );

  return { isUnverifiedSession };
};
