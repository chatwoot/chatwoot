<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Banner from 'dashboard/components/ui/Banner.vue';

// Warns every agent when the on-prem installation license is close to expiry or already in its
// grace period. The payload comes from the server (Licensing::Installation.banner) with the page.
const { t } = useI18n();
const globalConfig = useMapGetter('globalConfig/get');

const banner = computed(() => {
  const info = globalConfig.value?.installationLicense;
  if (!info) return null;

  if (info.state === 'grace') {
    return {
      scheme: 'alert',
      message: t('LICENSE.INSTALLATION_GRACE', { date: info.grace_ends_at }),
    };
  }
  if (info.state === 'expiring') {
    return {
      scheme: 'warning',
      message: t('LICENSE.INSTALLATION_EXPIRING', {
        days: Math.max(info.days_left ?? 0, 0),
      }),
    };
  }
  return null;
});

// Separate from expiry: warns as soon as any metric (accounts/agents/inboxes/messages) is close
// to or at its license limit, regardless of how much time is left on the license itself. Shows
// only the single worst metric at a time so agents never see a stack of these.
const quotaBanner = computed(() => {
  const quotas = globalConfig.value?.installationLicense?.quotas;
  if (!quotas?.length) return null;

  const worst = quotas.find(quota => quota.at_limit) || quotas[0];
  const metric = t(`LICENSE.QUOTA_METRIC.${worst.metric}`);
  return {
    scheme: worst.at_limit ? 'alert' : 'warning',
    message: t(
      worst.at_limit ? 'LICENSE.QUOTA_AT_LIMIT' : 'LICENSE.QUOTA_NEAR_LIMIT',
      {
        metric,
        used: worst.used,
        limit: worst.limit,
      }
    ),
  };
});
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div v-if="banner || quotaBanner">
    <Banner
      v-if="banner"
      :color-scheme="banner.scheme"
      :banner-message="banner.message"
    />
    <Banner
      v-if="quotaBanner"
      :color-scheme="quotaBanner.scheme"
      :banner-message="quotaBanner.message"
    />
  </div>
</template>
