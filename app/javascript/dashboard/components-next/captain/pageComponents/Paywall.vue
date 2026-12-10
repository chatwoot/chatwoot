<script setup>
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useTrialStatus } from 'dashboard/composables/useTrialStatus';

import TrialPaywall from 'dashboard/components-next/paywall/TrialPaywall.vue';
import BasePaywallModal from 'dashboard/routes/dashboard/settings/components/BasePaywallModal.vue';

const props = defineProps({
  featurePrefix: {
    type: String,
    default: 'CAPTAIN',
  },
});

const PREVIEW_CARDS = [1, 2, 3, 4, 5, 6, 7, 8, 9];

const router = useRouter();
const currentUser = useMapGetter('getCurrentUser');

const isSuperAdmin = computed(() => {
  return currentUser.value.type === 'SuperAdmin';
});
const { accountId, isOnChatwootCloud } = useAccount();
const { isTrialWithoutCard } = useTrialStatus();
const { te } = useI18n();

// During a trial without a card, Captain unlocks once a card is added rather than by upgrading.
const showTrialPaywall = computed(() => {
  const trialKey = `${props.featurePrefix}.TRIAL_PAYWALL.TITLE`;
  return (
    isOnChatwootCloud.value &&
    isTrialWithoutCard.value &&
    (te(trialKey) || te(trialKey, 'en'))
  );
});

const i18nKey = computed(() =>
  isOnChatwootCloud.value ? 'PAYWALL' : 'ENTERPRISE_PAYWALL'
);

const openBilling = () => {
  router.push({
    name: 'billing_settings_index',
    params: { accountId: accountId.value },
  });
};
</script>

<template>
  <div
    v-if="showTrialPaywall"
    class="grid overflow-hidden relative place-content-center py-10 mx-auto w-full max-w-5xl h-full min-h-[34rem]"
  >
    <!-- A faded preview of the page Captain unlocks, so the paywall sits on the feature rather than on a blank page -->
    <div
      aria-hidden="true"
      class="grid absolute inset-0 grid-cols-1 gap-4 content-start p-1 pointer-events-none select-none sm:grid-cols-2 lg:grid-cols-3 blur-[1px]"
    >
      <div
        v-for="card in PREVIEW_CARDS"
        :key="card"
        class="p-5 space-y-4 rounded-xl border border-n-weak bg-n-solid-2"
      >
        <div class="flex gap-3 items-center">
          <span class="rounded-lg size-8 bg-n-iris-3" />
          <span class="w-28 h-2.5 rounded-full bg-n-slate-5" />
        </div>
        <span class="block w-full h-2 rounded-full bg-n-slate-4" />
        <span class="block w-4/5 h-2 rounded-full bg-n-slate-4" />
        <span class="block w-3/5 h-2 rounded-full bg-n-slate-4" />
      </div>
    </div>
    <div
      aria-hidden="true"
      class="absolute inset-0 bg-gradient-to-b from-n-surface-1/40 via-n-surface-1/60 to-n-surface-1"
    />
    <TrialPaywall class="relative mx-auto" :feature-prefix="featurePrefix" />
  </div>
  <div
    v-else
    class="w-full max-w-5xl mx-auto h-full max-h-[448px] grid place-content-center"
  >
    <BasePaywallModal
      class="mx-auto"
      :feature-prefix="featurePrefix"
      :i18n-key="i18nKey"
      :is-super-admin="isSuperAdmin"
      :is-on-chatwoot-cloud="isOnChatwootCloud"
      @upgrade="openBilling"
    />
  </div>
</template>
