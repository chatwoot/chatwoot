<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import ZaloCallsAPI from 'dashboard/api/zaloCalls';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Select from 'dashboard/components-next/select/Select.vue';

const props = defineProps({
  contactId: { type: [String, Number], required: true },
  phone: { type: String, default: '' },
  // Preselects this inbox when it is a Zalo OA inbox (the open conversation's inbox).
  inboxId: { type: [String, Number], default: null },
  icon: { type: String, default: '' },
  tooltipLabel: { type: String, default: '' },
});

// Zalo's reason codes for asking a customer's permission to be called.
const REASON_CODES = [101, 103, 105, 106, 107];
const CALL_TYPES = ['audio', 'video', 'audio_and_video'];
// States in which another paid request would be wasted.
const BLOCKING_STATUSES = ['allowed', 'pending', 'blocked'];

const { t } = useI18n();
const inboxes = useMapGetter('inboxes/getInboxes');

const dialogRef = ref(null);
const selectedInboxId = ref(null);
const consent = ref(null);
const reasonCode = ref(REASON_CODES[0]);
const callType = ref(CALL_TYPES[0]);
const isLoading = ref(false);
const isRequesting = ref(false);
const errorMessage = ref('');

const zaloOaInboxes = computed(() =>
  inboxes.value.filter(inbox => inbox.channel_type === INBOX_TYPES.ZALO_OA)
);
const inboxOptions = computed(() =>
  zaloOaInboxes.value.map(inbox => ({ value: inbox.id, label: inbox.name }))
);
const reasonOptions = REASON_CODES.map(code => ({
  value: code,
  label: t(`ZALO_CALLS.CONSENT.REASONS.${code}`),
}));
const callTypeOptions = CALL_TYPES.map(type => ({
  value: type,
  label: t(`ZALO_CALLS.CONSENT.CALL_TYPES.${type.toUpperCase()}`),
}));

const statusLabel = computed(() => {
  if (!consent.value) return '';
  const { status, expires_at: expiresAt } = consent.value;
  if (status === 'allowed' && expiresAt) {
    return t('ZALO_CALLS.CONSENT.STATUS.ALLOWED_UNTIL', {
      time: new Date(expiresAt).toLocaleString(),
    });
  }
  return t(`ZALO_CALLS.CONSENT.STATUS.${status.toUpperCase()}`);
});
const canRequest = computed(
  () =>
    !!props.phone &&
    !!consent.value &&
    !BLOCKING_STATUSES.includes(consent.value.status)
);

const responseError = (error, fallback) =>
  error?.response?.data?.error || error?.response?.data?.message || fallback;

const loadConsent = async () => {
  if (!selectedInboxId.value || !props.phone) return;
  isLoading.value = true;
  consent.value = null;
  errorMessage.value = '';
  try {
    const { data } = await ZaloCallsAPI.getConsent(
      selectedInboxId.value,
      props.contactId
    );
    consent.value = data;
  } catch (error) {
    errorMessage.value = responseError(
      error,
      t('ZALO_CALLS.CONSENT.LOAD_ERROR')
    );
  } finally {
    isLoading.value = false;
  }
};

watch(selectedInboxId, loadConsent);

const openDialog = () => {
  const preselected = zaloOaInboxes.value.find(
    inbox => inbox.id === Number(props.inboxId)
  );
  const inboxId = (preselected || zaloOaInboxes.value[0]).id;
  dialogRef.value?.open();
  if (selectedInboxId.value === inboxId) {
    loadConsent();
  } else {
    selectedInboxId.value = inboxId;
  }
};

const requestConsent = async () => {
  if (!canRequest.value) return;
  isRequesting.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZaloCallsAPI.requestConsent(selectedInboxId.value, {
      contactId: props.contactId,
      reasonCode: reasonCode.value,
      callType: callType.value,
    });
    consent.value = data;
    useAlert(t('ZALO_CALLS.CONSENT.REQUESTED'));
  } catch (error) {
    errorMessage.value = responseError(
      error,
      t('ZALO_CALLS.CONSENT.REQUEST_ERROR')
    );
  } finally {
    isRequesting.value = false;
  }
};
</script>

<template>
  <Button
    v-if="zaloOaInboxes.length"
    v-tooltip.top-end="tooltipLabel || null"
    :icon="icon"
    size="sm"
    slate
    faded
    type="button"
    @click="openDialog"
  />
  <Dialog
    ref="dialogRef"
    :title="t('ZALO_CALLS.CONSENT.TITLE')"
    :confirm-button-label="t('ZALO_CALLS.CONSENT.SEND')"
    :is-loading="isRequesting"
    :disable-confirm-button="!canRequest"
    @confirm="requestConsent"
  >
    <div class="flex flex-col gap-4">
      <p class="mb-0 text-sm text-n-slate-12">
        <span v-if="phone">
          {{ t('ZALO_CALLS.CONSENT.RECIPIENT', { phone }) }}
        </span>
        <span v-else class="text-n-ruby-11">
          {{ t('ZALO_CALLS.CONSENT.NO_PHONE') }}
        </span>
      </p>

      <div v-if="inboxOptions.length > 1" class="flex flex-col gap-1">
        <label class="text-sm font-medium text-n-slate-12">
          {{ t('ZALO_CALLS.CONSENT.INBOX_LABEL') }}
        </label>
        <Select v-model="selectedInboxId" :options="inboxOptions" />
      </div>

      <div v-if="phone" class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('ZALO_CALLS.CONSENT.STATUS_LABEL') }}
        </span>
        <span class="text-sm text-n-slate-11">
          {{ isLoading ? t('ZALO_CALLS.CONSENT.LOADING') : statusLabel }}
        </span>
      </div>

      <template v-if="canRequest">
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium text-n-slate-12">
            {{ t('ZALO_CALLS.CONSENT.REASON_LABEL') }}
          </label>
          <Select v-model="reasonCode" :options="reasonOptions" />
        </div>
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium text-n-slate-12">
            {{ t('ZALO_CALLS.CONSENT.CALL_TYPE_LABEL') }}
          </label>
          <Select v-model="callType" :options="callTypeOptions" />
        </div>
        <p class="mb-0 text-xs text-n-amber-11">
          {{ t('ZALO_CALLS.CONSENT.COST_NOTE') }}
        </p>
      </template>

      <p v-if="errorMessage" class="mb-0 text-sm text-n-ruby-11">
        {{ errorMessage }}
      </p>
    </div>
  </Dialog>
</template>
