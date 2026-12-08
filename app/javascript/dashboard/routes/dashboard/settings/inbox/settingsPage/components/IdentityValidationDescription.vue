<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

const { t } = useI18n();
const { isCloudFeatureEnabled } = useAccount();

const description = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.SIGNED_IDENTITY)
    ? t(
        'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.DESCRIPTION_WITH_SIGNED_TOKEN'
      )
    : t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.DESCRIPTION')
);
</script>

<template>
  <p class="mb-0 text-body-main text-n-slate-11">
    {{ description }}
  </p>
</template>
