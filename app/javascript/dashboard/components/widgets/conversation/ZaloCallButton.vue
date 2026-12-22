<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { useSoftphoneStore } from 'dashboard/stores/softphone';
import ZaloCallsAPI from 'dashboard/api/zaloCalls';
import NextButton from 'dashboard/components-next/button/Button.vue';

// Calls the customer of a Zalo OA conversation from the agent's softphone. The PBX routes the
// `zalo-<OAID>-<callee>` number the backend builds to Zalo Cloud Connect.
const props = defineProps({
  inbox: { type: Object, default: () => ({}) },
  chat: { type: Object, default: () => ({}) },
});

const { t } = useI18n();
const softphone = useSoftphoneStore();
const isLoading = ref(false);

const isZaloOaInbox = computed(
  () => props.inbox?.channel_type === INBOX_TYPES.ZALO_OA
);
const isDisabled = computed(
  () =>
    isLoading.value || softphone.hasSession || softphone.status === 'calling'
);

const responseError = error =>
  error?.response?.data?.error || t('ZALO_CALLS.DIAL.FAILED');

const startCall = async () => {
  if (!softphone.registered) {
    useAlert(t('ZALO_CALLS.DIAL.SOFTPHONE_NOT_READY'));
    return;
  }
  isLoading.value = true;
  try {
    const { data } = await ZaloCallsAPI.getDialString(
      props.inbox.id,
      props.chat.id
    );
    if (data.dial_string) {
      softphone.call(data.dial_string);
    } else if (data.reason === 'no_phone') {
      useAlert(t('ZALO_CALLS.DIAL.NO_PHONE'));
    } else {
      useAlert(t('ZALO_CALLS.DIAL.CONSENT_REQUIRED'));
    }
  } catch (error) {
    useAlert(responseError(error));
  } finally {
    isLoading.value = false;
  }
};
</script>

<template>
  <NextButton
    v-if="isZaloOaInbox"
    v-tooltip.bottom="t('ZALO_CALLS.DIAL.BUTTON')"
    sm
    ghost
    slate
    icon="i-ph-phone-call"
    :is-loading="isLoading"
    :disabled="isDisabled"
    @click="startCall"
  />
</template>
