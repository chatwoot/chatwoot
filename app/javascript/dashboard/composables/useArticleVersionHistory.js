import { computed } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export function useArticleVersionHistory() {
  const { shouldShowPaywall, isFeatureFlagEnabled } = usePolicy();
  const showPaywall = computed(() =>
    shouldShowPaywall(FEATURE_FLAGS.ARTICLE_VERSION_HISTORY)
  );
  const canUseVersionHistory = computed(
    () =>
      isFeatureFlagEnabled(FEATURE_FLAGS.ARTICLE_VERSION_HISTORY) &&
      !showPaywall.value
  );

  return { canUseVersionHistory, showPaywall };
}
