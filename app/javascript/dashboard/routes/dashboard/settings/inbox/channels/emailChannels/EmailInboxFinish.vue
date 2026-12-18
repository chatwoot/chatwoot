<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useBranding } from 'shared/composables/useBranding';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
  inboxId: {
    type: [String, Number],
    required: true,
  },
});

const { t } = useI18n();
const { replaceInstallationName } = useBranding();

const showForwardingAddress = computed(
  () => !props.inbox.imap_enabled && props.inbox.forwarding_enabled
);
const message = computed(() => {
  if (props.inbox.imap_enabled) {
    return t('INBOX_MGMT.ADD.EMAIL_CHANNEL.FINISH_MESSAGE_IMAP_SMTP');
  }
  return showForwardingAddress.value
    ? t('INBOX_MGMT.ADD.EMAIL_CHANNEL.FINISH_MESSAGE_FORWARDING')
    : t('INBOX_MGMT.ADD.EMAIL_CHANNEL.FINISH_MESSAGE_NO_FORWARDING');
});
</script>

<template>
  <div class="w-full text-center flex flex-col items-center">
    <p class="text-base text-n-slate-11 mt-4 max-w-2xl leading-7">
      {{ replaceInstallationName(message) }}
    </p>

    <div v-if="showForwardingAddress" class="w-full max-w-xl mt-8">
      <p class="mb-4 font-medium text-n-slate-11">
        {{ $t('INBOX_MGMT.ADD.EMAIL_CHANNEL.FORWARDING_ADDRESS_LABEL') }}
      </p>
      <woot-code lang="html" :script="inbox.forward_to_email" />
      <p class="mt-4 text-sm text-n-slate-11 max-w-md mx-auto leading-6">
        {{ $t('INBOX_MGMT.ADD.EMAIL_CHANNEL.FORWARDING_RULE_HELP') }}
      </p>
    </div>

    <p v-else class="mt-8 text-sm text-n-slate-11 pb-4 max-w-xl leading-6">
      <router-link
        :to="{
          name: 'settings_inbox_show',
          params: { inboxId: inboxId, tab: 'configuration' },
        }"
        class="text-n-woot-600 hover:text-n-woot-700 underline"
      >
        {{ $t('INBOX_MGMT.ADD.EMAIL_CHANNEL.CONFIGURE_EMAIL_SETTINGS_LINK') }}
      </router-link>
      {{ $t('INBOX_MGMT.ADD.EMAIL_CHANNEL.MANAGE_SMTP_IMAP_TEXT') }}
    </p>
  </div>
</template>
