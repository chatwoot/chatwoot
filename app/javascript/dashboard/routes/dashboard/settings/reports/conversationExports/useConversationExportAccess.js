import { computed } from 'vue';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useFunctionGetter, useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

export function useConversationExportAccess() {
  const { isAdmin } = useAdmin();
  const accountId = useMapGetter('getCurrentAccountId');
  const reportsEnabled = useFunctionGetter(
    'accounts/isFeatureEnabledonAccount',
    accountId,
    FEATURE_FLAGS.REPORTS
  );
  return computed(() => isAdmin.value && reportsEnabled.value);
}
