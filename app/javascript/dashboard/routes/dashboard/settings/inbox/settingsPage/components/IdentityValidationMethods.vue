<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import HmacSecretKey from './HmacSecretKey.vue';
import SigningKeys from './SigningKeys.vue';

defineProps({
  inbox: {
    type: Object,
    required: true,
  },
});

const METHODS = {
  HMAC: 'hmac',
  SIGNED_TOKEN: 'signed_token',
};
const HMAC_DOCS_URL =
  'https://www.chatwoot.com/docs/product/channels/live-chat/sdk/identity-validation/';

const { t } = useI18n();
const { isCloudFeatureEnabled } = useAccount();

const isSignedTokenEnabled = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.SIGNED_IDENTITY)
);

// Both methods work at the same time, so the tabs only choose which settings to show
const activeMethod = ref(METHODS.SIGNED_TOKEN);

const tabs = computed(() => [
  {
    key: METHODS.SIGNED_TOKEN,
    label: t(
      'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.SIGNED_TOKEN'
    ),
  },
  {
    key: METHODS.HMAC,
    label: t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.HMAC'),
  },
]);

const isHmacShown = computed(
  () => !isSignedTokenEnabled.value || activeMethod.value === METHODS.HMAC
);

const activeTabIndex = computed(() =>
  tabs.value.findIndex(tab => tab.key === activeMethod.value)
);

const selectTab = tab => {
  activeMethod.value = tab.key;
};
</script>

<template>
  <div class="flex flex-col gap-3 w-full">
    <template v-if="isSignedTokenEnabled">
      <TabBar
        :tabs="tabs"
        :initial-active-tab="activeTabIndex"
        @tab-changed="selectTab"
      />
      <p class="mb-0 text-label-small text-n-slate-11">
        {{ $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.EITHER') }}
      </p>
    </template>

    <!-- v-show keeps a new key's secret on screen when the admin looks at the other tab -->
    <SigningKeys
      v-if="isSignedTokenEnabled"
      v-show="activeMethod === METHODS.SIGNED_TOKEN"
      :inbox="inbox"
    />

    <div v-show="isHmacShown" class="flex flex-col gap-3">
      <Banner v-if="isSignedTokenEnabled" color="amber">
        {{
          $t(
            'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.METHODS.HMAC_DEPRECATED'
          )
        }}
      </Banner>
      <div>
        <p class="mb-1 text-sm font-medium text-n-slate-12">
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.SECRET_KEY') }}
        </p>
        <HmacSecretKey :inbox="inbox" />
        <p class="mt-1.5 mb-0 text-label-small text-n-slate-11">
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.HMAC_DESCRIPTION') }}
          <a
            target="_blank"
            rel="noopener noreferrer"
            :href="HMAC_DOCS_URL"
            class="text-n-blue-11 hover:underline text-label-small"
          >
            {{ $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.VIEW_DOCS') }}
          </a>
        </p>
      </div>
    </div>
  </div>
</template>
