<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useFunctionGetter, useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { findSearchedAssistant } from '../constants';

import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import IntegrationCard from 'dashboard/components-next/integration-card/IntegrationCard.vue';

const props = defineProps({
  settings: { type: Object, required: true },
});

const emit = defineEmits(['chooseAssistant']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const assistants = useMapGetter('captainAssistants/getRecords');
const linearIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'linear'
);

const knowledgeDescription = computed(() => {
  if (!assistants.value.length) {
    return t('COPILOT_SETTINGS.TOOLS.GROUPS.FAQS.NO_ASSISTANTS');
  }
  return t('COPILOT_SETTINGS.TOOLS.GROUPS.FAQS.DESCRIPTION', {
    name: findSearchedAssistant(props.settings, assistants.value).name,
  });
});

// Groups Captain::Copilot::TurnService::TOOLS and WORKFLOW_TOOLS for admins; update these groups when that list changes
const builtInTools = computed(() => {
  const tools = [
    {
      // get_conversation, get_contact, search_contacts, get_report, get_account_directory, get_data,
      // review_conversations, continue_review, display, act
      key: 'CONVERSATIONS',
      icon: 'i-lucide-messages-square',
      title: t('COPILOT_SETTINGS.TOOLS.GROUPS.CONVERSATIONS.TITLE'),
      description: t('COPILOT_SETTINGS.TOOLS.GROUPS.CONVERSATIONS.DESCRIPTION'),
    },
    {
      // search_articles, get_article
      key: 'ARTICLES',
      icon: 'i-lucide-library-big',
      title: t('COPILOT_SETTINGS.TOOLS.GROUPS.ARTICLES.TITLE'),
      description: t('COPILOT_SETTINGS.TOOLS.GROUPS.ARTICLES.DESCRIPTION'),
    },
    {
      // search_documentation
      key: 'FAQS',
      icon: 'i-lucide-book-open',
      title: t('COPILOT_SETTINGS.TOOLS.GROUPS.FAQS.TITLE'),
      description: knowledgeDescription.value,
    },
  ];

  // search_linear_issues is offered only when the account has connected Linear. The row is hidden when Linear is not
  // available on this installation at all.
  if (linearIntegration.value.id) {
    const isConnected = linearIntegration.value.enabled;
    tools.push({
      key: 'LINEAR',
      integrationId: 'linear',
      isConnected,
      title: t('COPILOT_SETTINGS.TOOLS.GROUPS.LINEAR.TITLE'),
      description: isConnected
        ? t('COPILOT_SETTINGS.TOOLS.GROUPS.LINEAR.DESCRIPTION')
        : t('COPILOT_SETTINGS.TOOLS.GROUPS.LINEAR.NOT_CONNECTED_DESCRIPTION'),
    });
  }
  return tools;
});

// Custom tools and MCP servers belong to an assistant today, so Copilot cannot use any of these yet
const addOptions = computed(() => [
  {
    key: 'CATALOG',
    icon: 'i-lucide-store',
    title: t('COPILOT_SETTINGS.TOOLS.ADD_MORE.CATALOG.TITLE'),
    description: t('COPILOT_SETTINGS.TOOLS.ADD_MORE.CATALOG.DESCRIPTION'),
  },
  {
    key: 'MCP',
    icon: 'i-lucide-server',
    title: t('COPILOT_SETTINGS.TOOLS.ADD_MORE.MCP.TITLE'),
    description: t('COPILOT_SETTINGS.TOOLS.ADD_MORE.MCP.DESCRIPTION'),
  },
  {
    key: 'CUSTOM',
    icon: 'i-lucide-wrench',
    title: t('COPILOT_SETTINGS.TOOLS.ADD_MORE.CUSTOM.TITLE'),
    description: t('COPILOT_SETTINGS.TOOLS.ADD_MORE.CUSTOM.DESCRIPTION'),
  },
]);
</script>

<template>
  <div class="flex flex-col gap-4">
    <SettingsToggleSection
      :header="t('COPILOT_SETTINGS.TOOLS.BUILT_IN.TITLE')"
      :description="t('COPILOT_SETTINGS.TOOLS.BUILT_IN.DESCRIPTION')"
      hide-toggle
      compact
    >
      <template #editor>
        <ul class="flex flex-col divide-y divide-n-weak">
          <li
            v-for="tool in builtInTools"
            :key="tool.key"
            class="flex flex-wrap items-center gap-3 px-4 py-3"
          >
            <div
              class="flex items-center justify-center rounded-lg size-9 shrink-0 bg-n-alpha-2 text-n-slate-12"
            >
              <Icon v-if="tool.icon" :icon="tool.icon" class="size-5" />
              <template v-else>
                <img
                  :src="`/dashboard/images/integrations/${tool.integrationId}.png`"
                  class="size-5 dark:hidden"
                />
                <img
                  :src="`/dashboard/images/integrations/${tool.integrationId}-dark.png`"
                  class="size-5 hidden dark:block"
                />
              </template>
            </div>
            <div class="flex flex-col flex-1 min-w-0 gap-0.5">
              <h3 class="text-heading-3 text-n-slate-12">{{ tool.title }}</h3>
              <span class="text-body-main text-n-slate-11">
                {{ tool.description }}
              </span>
            </div>
            <Button
              v-if="tool.key === 'FAQS'"
              :label="t('COPILOT_SETTINGS.TOOLS.GROUPS.FAQS.CHOOSE')"
              sm
              faded
              slate
              @click="emit('chooseAssistant')"
            />
            <router-link
              v-else-if="tool.key === 'LINEAR' && !tool.isConnected"
              :to="accountScopedRoute('settings_integrations_linear')"
              class="shrink-0"
            >
              <Button
                :label="t('COPILOT_SETTINGS.TOOLS.CONNECT_LINEAR')"
                sm
                faded
                slate
                trailing-icon
                icon="i-lucide-arrow-right"
              />
            </router-link>
            <Label
              v-else-if="tool.key === 'LINEAR'"
              :label="t('COPILOT_SETTINGS.TOOLS.STATUS.CONNECTED')"
              color="teal"
              compact
            />
          </li>
        </ul>
      </template>
    </SettingsToggleSection>

    <SettingsToggleSection
      :header="t('COPILOT_SETTINGS.TOOLS.ADD_MORE.TITLE')"
      :description="t('COPILOT_SETTINGS.TOOLS.ADD_MORE.DESCRIPTION')"
      hide-toggle
    >
      <template #editor>
        <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <IntegrationCard
            v-for="option in addOptions"
            :key="option.key"
            :icon="option.icon"
            :title="option.title"
            :description="option.description"
          >
            <Label
              :label="t('COPILOT_SETTINGS.TOOLS.ADD_MORE.COMING_SOON')"
              class="self-start"
              compact
            />
          </IntegrationCard>
        </div>
      </template>
    </SettingsToggleSection>
  </div>
</template>
