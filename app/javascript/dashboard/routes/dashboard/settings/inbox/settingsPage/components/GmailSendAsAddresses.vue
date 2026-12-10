<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { dynamicTime } from 'shared/helpers/timeHelper';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Label from 'dashboard/components-next/label/Label.vue';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
});

const { t } = useI18n();
const store = useStore();
const isRefreshing = ref(false);

const aliases = computed(() => props.inbox.email_aliases || []);

const lastSyncedText = computed(() => {
  const syncedAt = props.inbox.email_aliases_synced_at;
  if (!syncedAt) {
    return t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.NEVER_SYNCED');
  }
  return t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.LAST_SYNCED', {
    time: dynamicTime(syncedAt),
  });
});

const refreshAliases = async () => {
  isRefreshing.value = true;
  try {
    await store.dispatch('inboxes/syncEmailAliases', props.inbox.id);
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.ERROR_MESSAGE'));
  } finally {
    isRefreshing.value = false;
  }
};
</script>

<template>
  <SettingsToggleSection
    :header="$t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.TITLE')"
    :description="$t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.DESCRIPTION')"
    hide-toggle
    compact
  >
    <template #hiddenToggle>
      <NextButton
        faded
        slate
        xs
        icon="i-lucide-refresh-cw"
        :label="$t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.REFRESH')"
        :is-loading="isRefreshing"
        @click="refreshAliases"
      />
    </template>
    <template #editor>
      <ul class="list-none m-0 p-0 divide-y divide-n-weak">
        <li class="flex items-center justify-between gap-3 px-4 py-2.5">
          <span class="text-body-main text-n-slate-12 truncate">
            {{ inbox.email }}
          </span>
          <Label
            :label="
              $t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.MAIN_ADDRESS')
            "
            compact
          />
        </li>
        <li
          v-for="alias in aliases"
          :key="alias"
          class="flex items-center justify-between gap-3 px-4 py-2.5"
        >
          <span class="text-body-main text-n-slate-12 truncate">
            {{ alias }}
          </span>
          <Label
            :label="$t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.READY')"
            color="teal"
            compact
          />
        </li>
        <li
          v-if="!aliases.length"
          class="px-4 py-2.5 text-body-main text-n-slate-11"
        >
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.SEND_AS_ADDRESSES.EMPTY') }}
        </li>
      </ul>
      <p
        class="m-0 px-4 py-2.5 border-t border-n-weak text-label-small text-n-slate-11"
      >
        {{ lastSyncedText }}
      </p>
    </template>
  </SettingsToggleSection>
</template>
