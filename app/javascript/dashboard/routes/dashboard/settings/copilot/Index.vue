<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useCaptain } from 'dashboard/composables/useCaptain';
import { useBranding } from 'shared/composables/useBranding';

import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CaptainPaywall from 'next/captain/pageComponents/Paywall.vue';
import GeneralTab from './components/GeneralTab.vue';
import ToolsTab from './components/ToolsTab.vue';

const { t } = useI18n();
const store = useStore();
const { currentAccount, updateAccount } = useAccount();
const { captainEnabled } = useCaptain();
const { replaceInstallationName } = useBranding();

const TABS = { GENERAL: 'general', TOOLS: 'tools' };
const tabs = computed(() => [
  { key: TABS.GENERAL, label: t('COPILOT_SETTINGS.TABS.GENERAL') },
  { key: TABS.TOOLS, label: t('COPILOT_SETTINGS.TABS.TOOLS') },
]);
const activeTab = ref(TABS.GENERAL);
const activeTabIndex = computed(() =>
  tabs.value.findIndex(tab => tab.key === activeTab.value)
);

const copilotSettings = computed(
  () => currentAccount.value?.settings?.copilot || {}
);

const saveSettings = async changes => {
  try {
    await updateAccount({ copilot: changes }, { silent: true });
    useAlert(t('COPILOT_SETTINGS.API.SUCCESS'));
  } catch {
    useAlert(t('COPILOT_SETTINGS.API.ERROR'));
  }
};

// Fetched once for the page: a refetch on every tab switch would blink the Copilot panel, which hides while assistants load
onMounted(() => {
  store.dispatch('captainAssistants/get');
  store.dispatch('integrations/get');
});
</script>

<template>
  <SettingsLayout
    :is-loading="!currentAccount?.id"
    :loading-message="t('COPILOT_SETTINGS.LOADING')"
  >
    <template #header>
      <BaseSettingsHeader
        :title="t('COPILOT_SETTINGS.TITLE')"
        :description="
          replaceInstallationName(t('COPILOT_SETTINGS.DESCRIPTION'))
        "
        :link-text="t('COPILOT_SETTINGS.LINK_TEXT')"
        feature-name="copilot"
      >
        <template v-if="captainEnabled" #tabs>
          <TabBar
            :tabs="tabs"
            :initial-active-tab="activeTabIndex"
            @tab-changed="tab => (activeTab = tab.key)"
          />
        </template>
      </BaseSettingsHeader>
    </template>
    <template #body>
      <CaptainPaywall v-if="!captainEnabled" />
      <GeneralTab
        v-else-if="activeTab === TABS.GENERAL"
        :settings="copilotSettings"
        @update="saveSettings"
      />
      <ToolsTab
        v-else
        :settings="copilotSettings"
        @choose-assistant="activeTab = TABS.GENERAL"
      />
    </template>
  </SettingsLayout>
</template>
