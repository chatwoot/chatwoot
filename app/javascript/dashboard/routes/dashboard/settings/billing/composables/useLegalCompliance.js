import { onActivated, onDeactivated, onMounted, ref } from 'vue';
import EnterpriseAccountAPI from 'dashboard/api/enterprise/account';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';

export function useLegalCompliance() {
  const { run, abort } = useAbortableRequest();
  const dpaSigningUrl = ref('');
  const billingHelp = ref('');
  let needsRefresh = false;

  const reset = () => {
    dpaSigningUrl.value = '';
    billingHelp.value = '';
  };

  const fetchLegalCompliance = async () => {
    try {
      await run(async signal => {
        const { data } = await EnterpriseAccountAPI.getLegalCompliance({
          signal,
        });
        if (signal.aborted) return;

        dpaSigningUrl.value = data.dpa_signing_url || '';
        billingHelp.value = data.billing_help || '';
      });
    } catch {
      reset();
    }
  };

  onMounted(fetchLegalCompliance);

  onDeactivated(() => {
    needsRefresh = true;
    abort();
    reset();
  });

  onActivated(() => {
    if (!needsRefresh) return;

    needsRefresh = false;
    fetchLegalCompliance();
  });

  return { dpaSigningUrl, billingHelp };
}
