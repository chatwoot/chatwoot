<script setup>
import { ref, computed } from 'vue';
import ForwardToOption from './emailChannels/ForwardToOption.vue';
import Microsoft from './emailChannels/Microsoft.vue';
import Google from './emailChannels/Google.vue';
import ImapSmtpOption from './emailChannels/ImapSmtpOption.vue';
import ChannelSelector from 'dashboard/components/ChannelSelector.vue';
import PageHeader from '../../SettingsSubPageHeader.vue';
import TrialPaywall from 'dashboard/components-next/paywall/TrialPaywall.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useTrialStatus } from 'dashboard/composables/useTrialStatus';

import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useAccount } from 'dashboard/composables/useAccount';
import { useStoreGetters } from 'dashboard/composables/store';
import { useI18n } from 'vue-i18n';
import { useBranding } from 'shared/composables/useBranding';

const provider = ref('');

const getters = useStoreGetters();
const { t } = useI18n();
const { replaceInstallationName } = useBranding();
const { currentAccount } = useAccount();

const globalConfig = getters['globalConfig/get'];
const isAChatwootInstance = getters['globalConfig/isAChatwootInstance'];
const { isCloudFeatureEnabled } = useAccount();
const { isTrialWithoutCard } = useTrialStatus();

const needsCardForTrial = computed(
  () =>
    isTrialWithoutCard.value &&
    !isCloudFeatureEnabled(FEATURE_FLAGS.CHANNEL_EMAIL)
);

const isForwardingEnabled = computed(
  () =>
    currentAccount.value?.features?.[FEATURE_FLAGS.INBOUND_EMAILS] &&
    currentAccount.value.inbound_email_domain_present
);

const emailProviderList = computed(() => {
  return [
    {
      title: t('INBOX_MGMT.EMAIL_PROVIDERS.MICROSOFT.TITLE'),
      description: t('INBOX_MGMT.EMAIL_PROVIDERS.MICROSOFT.DESCRIPTION'),
      isEnabled: !!globalConfig.value.azureAppId,
      key: 'microsoft',
      icon: 'i-woot-outlook',
    },
    {
      title: t('INBOX_MGMT.EMAIL_PROVIDERS.GOOGLE.TITLE'),
      description: t('INBOX_MGMT.EMAIL_PROVIDERS.GOOGLE.DESCRIPTION'),
      isEnabled: !!window.chatwootConfig.googleOAuthClientId,
      key: 'google',
      icon: 'i-woot-gmail',
    },
    {
      title: t('INBOX_MGMT.EMAIL_PROVIDERS.FORWARDING.TITLE'),
      description: t('INBOX_MGMT.EMAIL_PROVIDERS.FORWARDING.DESCRIPTION'),
      isEnabled: isForwardingEnabled.value,
      key: 'forwarding',
      icon: 'i-lucide-forward',
      showWhenDisabled: true,
    },
    {
      title: t('INBOX_MGMT.EMAIL_PROVIDERS.OTHER_PROVIDERS.TITLE'),
      description: t('INBOX_MGMT.EMAIL_PROVIDERS.OTHER_PROVIDERS.DESCRIPTION'),
      isEnabled: true,
      key: 'other_provider',
      icon: 'i-woot-mail',
    },
  ].filter(
    providerConfig =>
      providerConfig.showWhenDisabled ||
      isAChatwootInstance.value ||
      providerConfig.isEnabled
  );
});

function onClick(emailProvider) {
  if (emailProvider.isEnabled) {
    provider.value = emailProvider.key;
  }
}
</script>

<template>
  <div v-if="!provider" class="h-full w-full p-6 col-span-6">
    <PageHeader
      class="max-w-4xl"
      :header-title="$t('INBOX_MGMT.ADD.EMAIL_PROVIDER.TITLE')"
      :header-content="
        replaceInstallationName($t('INBOX_MGMT.ADD.EMAIL_PROVIDER.DESCRIPTION'))
      "
    />
    <div v-if="needsCardForTrial" class="relative mt-6 max-w-3xl">
      <div
        aria-hidden="true"
        class="grid grid-cols-4 gap-6 pointer-events-none select-none blur-[1px]"
      >
        <ChannelSelector
          v-for="emailProvider in emailProviderList"
          :key="emailProvider.key"
          :title="emailProvider.title"
          :description="emailProvider.description"
          :icon="emailProvider.icon"
        />
      </div>
      <div
        aria-hidden="true"
        class="absolute inset-0 bg-gradient-to-b from-n-surface-1/40 via-n-surface-1/60 to-n-surface-1"
      />
      <TrialPaywall
        class="relative mx-auto -mt-16"
        feature-prefix="INBOX_MGMT"
        icon="i-woot-mail"
      />
    </div>
    <div v-else class="grid max-w-3xl grid-cols-4 gap-6 mx-0 mt-6">
      <ChannelSelector
        v-for="emailProvider in emailProviderList"
        :key="emailProvider.key"
        :title="emailProvider.title"
        :description="replaceInstallationName(emailProvider.description)"
        :icon="emailProvider.icon"
        :disabled="!emailProvider.isEnabled"
        @click="() => onClick(emailProvider)"
      />
    </div>
  </div>
  <Microsoft v-else-if="provider === 'microsoft'" />
  <Google v-else-if="provider === 'google'" />
  <ForwardToOption v-else-if="provider === 'forwarding'" />
  <ImapSmtpOption v-else-if="provider === 'other_provider'" />
</template>
