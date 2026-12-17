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
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <Banner
    v-if="banner"
    :color-scheme="banner.scheme"
    :banner-message="banner.message"
  />
</template>
