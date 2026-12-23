<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { findSearchedAssistant } from '../constants';

import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const props = defineProps({
  settings: { type: Object, required: true },
});

const emit = defineEmits(['update']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const assistants = useMapGetter('captainAssistants/getRecords');
const assistantFlags = useMapGetter('captainAssistants/getUIFlags');
const inboxes = useMapGetter('inboxes/getInboxes');

const isLoading = computed(() => assistantFlags.value.fetchingList);

// Missing means on, so accounts that never saved this page keep the prompts
const showOnHome = computed({
  get: () => props.settings.show_on_home !== false,
  set: value => emit('update', { show_on_home: value }),
});

const inboxNames = assistant =>
  inboxes.value
    .filter(inbox => assistant.inbox_ids?.includes(inbox.id))
    .map(inbox => inbox.name)
    .join(', ') || t('COPILOT_SETTINGS.KNOWLEDGE.NO_INBOXES');

const searchedAssistantId = computed(
  () => findSearchedAssistant(props.settings, assistants.value)?.id
);

const selectAssistant = id => {
  if (id !== searchedAssistantId.value) emit('update', { assistant_id: id });
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <SettingsToggleSection
      v-model="showOnHome"
      :header="t('COPILOT_SETTINGS.HOME_SCREEN.TITLE')"
      :description="t('COPILOT_SETTINGS.HOME_SCREEN.DESCRIPTION')"
    />

    <SettingsToggleSection
      :header="t('COPILOT_SETTINGS.KNOWLEDGE.TITLE')"
      :description="t('COPILOT_SETTINGS.KNOWLEDGE.DESCRIPTION')"
      hide-toggle
      compact
    >
      <template #editor>
        <div class="flex flex-col gap-4 p-4">
          <div v-if="isLoading" class="flex justify-center py-6">
            <Spinner />
          </div>
          <div
            v-else-if="!assistants.length"
            class="flex flex-col items-center gap-3 py-6 text-center"
          >
            <span
              class="flex items-center justify-center rounded-lg size-10 bg-n-alpha-2 text-n-slate-12"
            >
              <Icon icon="i-woot-captain" class="size-5" />
            </span>
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-3 text-n-slate-12">
                {{ t('COPILOT_SETTINGS.KNOWLEDGE.EMPTY.TITLE') }}
              </h3>
              <p class="mb-0 text-body-main text-n-slate-11">
                {{ t('COPILOT_SETTINGS.KNOWLEDGE.EMPTY.DESCRIPTION') }}
              </p>
            </div>
            <router-link
              :to="
                accountScopedRoute('captain_assistants_index', {
                  navigationPath: 'captain_assistants_overview_index',
                })
              "
            >
              <Button
                :label="t('COPILOT_SETTINGS.KNOWLEDGE.EMPTY.CREATE')"
                icon="i-lucide-plus"
                sm
              />
            </router-link>
          </div>
          <div
            v-else
            class="overflow-x-auto rounded-lg outline outline-1 -outline-offset-1 outline-n-weak"
          >
            <table class="min-w-full table-auto">
              <thead class="hidden md:table-header-group">
                <tr class="border-b border-n-weak">
                  <th class="py-3 ps-4 pe-3" />
                  <th
                    class="py-3 pe-4 text-start text-heading-3 text-n-slate-12"
                  >
                    {{ t('COPILOT_SETTINGS.KNOWLEDGE.TABLE.ASSISTANT') }}
                  </th>
                  <th
                    class="py-3 pe-4 text-start text-heading-3 text-n-slate-12 whitespace-nowrap"
                  >
                    {{ t('COPILOT_SETTINGS.KNOWLEDGE.TABLE.FAQS') }}
                  </th>
                  <th
                    class="py-3 pe-4 text-start text-heading-3 text-n-slate-12"
                  >
                    {{ t('COPILOT_SETTINGS.KNOWLEDGE.TABLE.INBOXES') }}
                  </th>
                </tr>
              </thead>
              <tbody class="divide-y divide-n-weak">
                <tr
                  v-for="assistant in assistants"
                  :key="assistant.id"
                  class="cursor-pointer transition-colors text-body-main"
                  :class="
                    searchedAssistantId === assistant.id
                      ? 'bg-n-alpha-1'
                      : 'hover:bg-n-alpha-1'
                  "
                  @click="selectAssistant(assistant.id)"
                >
                  <td class="py-3 ps-4 pe-3 align-top">
                    <input
                      type="radio"
                      name="copilot-assistant"
                      class="block mt-0.5 cursor-pointer size-4 accent-n-brand dark:[color-scheme:dark]"
                      :checked="searchedAssistantId === assistant.id"
                      :aria-label="assistant.name"
                    />
                  </td>
                  <td class="py-3 pe-4 align-top">
                    <div class="flex items-center gap-2">
                      <span class="hidden md:inline-flex">
                        <Avatar
                          :name="assistant.name"
                          :src="assistant.avatar_url"
                          :size="20"
                          rounded-full
                        />
                      </span>
                      <span class="text-n-slate-12">
                        {{ assistant.name }}
                      </span>
                    </div>
                    <p
                      class="flex flex-wrap gap-x-3 gap-y-1 mt-1 mb-0 text-label-small text-n-slate-11 md:hidden"
                    >
                      <span class="flex items-center gap-1">
                        <Icon
                          icon="i-lucide-book-open"
                          class="size-3.5 shrink-0"
                        />
                        {{
                          t(
                            'COPILOT_SETTINGS.KNOWLEDGE.FAQS_COUNT',
                            assistant.approved_responses_count || 0
                          )
                        }}
                      </span>
                      <span class="flex items-start gap-1">
                        <Icon
                          icon="i-lucide-inbox"
                          class="size-3.5 mt-px shrink-0"
                        />
                        {{ inboxNames(assistant) }}
                      </span>
                    </p>
                  </td>
                  <td
                    class="hidden py-3 pe-4 align-top text-n-slate-11 whitespace-nowrap md:table-cell"
                  >
                    {{ assistant.approved_responses_count || 0 }}
                  </td>
                  <td
                    class="hidden py-3 pe-4 align-top text-n-slate-11 md:table-cell"
                  >
                    {{ inboxNames(assistant) }}
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
          <p
            v-if="assistants.length"
            class="flex gap-1.5 items-start mb-0 text-label-small text-n-slate-11"
          >
            <Icon icon="i-lucide-info" class="size-3.5 mt-0.5 shrink-0" />
            {{ t('COPILOT_SETTINGS.KNOWLEDGE.SUGGEST_NOTE') }}
          </p>
        </div>
      </template>
    </SettingsToggleSection>
  </div>
</template>
