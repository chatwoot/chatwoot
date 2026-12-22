<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import ZbsTemplatesAPI from 'dashboard/api/zbsTemplates';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';

const props = defineProps({
  contactId: { type: [String, Number], required: true },
  phone: { type: String, default: '' },
  // Preselects this inbox when it is a Zalo OA inbox (the open conversation's inbox).
  inboxId: { type: [String, Number], default: null },
  label: { type: String, default: '' },
  icon: { type: String, default: '' },
  tooltipLabel: { type: String, default: '' },
  size: { type: String, default: 'sm' },
});

const { t } = useI18n();
const inboxes = useMapGetter('inboxes/getInboxes');

const dialogRef = ref(null);
const selectedInboxId = ref(null);
const templates = ref([]);
const syncedAt = ref(null);
const selectedTemplateId = ref('');
const templateData = ref({});
const isLoading = ref(false);
const isSyncing = ref(false);
const isSending = ref(false);
const showValidation = ref(false);
const errorMessage = ref('');

const zaloOaInboxes = computed(() =>
  inboxes.value.filter(inbox => inbox.channel_type === INBOX_TYPES.ZALO_OA)
);
const inboxOptions = computed(() =>
  zaloOaInboxes.value.map(inbox => ({ value: inbox.id, label: inbox.name }))
);
const templateOptions = computed(() =>
  templates.value.map(template => ({
    value: template.id,
    label: template.name,
  }))
);
const selectedTemplate = computed(() =>
  templates.value.find(template => template.id === selectedTemplateId.value)
);
const templateParams = computed(() => selectedTemplate.value?.params || []);

const paramError = param => {
  const value = templateData.value[param.name] || '';
  if (param.require && !value.trim()) return t('ZBS_TEMPLATES.PARAM_REQUIRED');
  if (param.maxLength && value.length > param.maxLength) {
    return t('ZBS_TEMPLATES.PARAM_TOO_LONG', { max: param.maxLength });
  }
  return '';
};
const hasParamErrors = computed(() =>
  templateParams.value.some(param => paramError(param))
);
const syncedAtLabel = computed(() =>
  syncedAt.value
    ? t('ZBS_TEMPLATES.SYNCED_AT', {
        time: new Date(syncedAt.value).toLocaleString(),
      })
    : t('ZBS_TEMPLATES.NEVER_SYNCED')
);

const responseError = (error, fallback) =>
  error?.response?.data?.error || error?.response?.data?.message || fallback;

const applyTemplates = data => {
  templates.value = data.templates || [];
  syncedAt.value = data.synced_at;
  if (!templates.value.some(item => item.id === selectedTemplateId.value)) {
    selectedTemplateId.value = '';
  }
};

const loadTemplates = async () => {
  if (!selectedInboxId.value) return;
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZbsTemplatesAPI.getAll(selectedInboxId.value);
    applyTemplates(data);
  } catch (error) {
    errorMessage.value = responseError(error, t('ZBS_TEMPLATES.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const syncTemplates = async () => {
  isSyncing.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZbsTemplatesAPI.sync(selectedInboxId.value);
    applyTemplates(data);
    useAlert(t('ZBS_TEMPLATES.SYNC_SUCCESS'));
  } catch (error) {
    errorMessage.value = responseError(error, t('ZBS_TEMPLATES.LOAD_ERROR'));
  } finally {
    isSyncing.value = false;
  }
};

watch(selectedInboxId, () => {
  templates.value = [];
  selectedTemplateId.value = '';
  loadTemplates();
});
watch(selectedTemplateId, () => {
  templateData.value = {};
  showValidation.value = false;
});

const openDialog = () => {
  const preselected = zaloOaInboxes.value.find(
    inbox => inbox.id === Number(props.inboxId)
  );
  const inboxId = (preselected || zaloOaInboxes.value[0]).id;
  errorMessage.value = '';
  dialogRef.value?.open();
  if (selectedInboxId.value === inboxId) {
    loadTemplates();
  } else {
    selectedInboxId.value = inboxId;
  }
};

const sendTemplate = async () => {
  showValidation.value = true;
  if (!selectedTemplate.value || hasParamErrors.value || !props.phone) return;

  isSending.value = true;
  errorMessage.value = '';
  try {
    await ZbsTemplatesAPI.sendMessage(selectedInboxId.value, {
      contactId: props.contactId,
      templateId: selectedTemplate.value.id,
      templateData: templateData.value,
    });
    useAlert(t('ZBS_TEMPLATES.SENT'));
    selectedTemplateId.value = '';
    dialogRef.value?.close();
  } catch (error) {
    errorMessage.value = responseError(error, t('ZBS_TEMPLATES.SEND_ERROR'));
  } finally {
    isSending.value = false;
  }
};
</script>

<template>
  <Button
    v-if="zaloOaInboxes.length"
    v-tooltip.top-end="tooltipLabel || null"
    :label="label"
    :icon="icon"
    :size="size"
    slate
    faded
    type="button"
    @click="openDialog"
  />
  <Dialog
    ref="dialogRef"
    :title="t('ZBS_TEMPLATES.TITLE')"
    :confirm-button-label="t('ZBS_TEMPLATES.SEND')"
    :is-loading="isSending"
    :disable-confirm-button="!selectedTemplate || !phone"
    overflow-y-auto
    @confirm="sendTemplate"
  >
    <div class="flex flex-col gap-4">
      <p class="mb-0 text-sm text-n-slate-12">
        <span v-if="phone">{{ t('ZBS_TEMPLATES.RECIPIENT', { phone }) }}</span>
        <span v-else class="text-n-ruby-11">{{
          t('ZBS_TEMPLATES.NO_PHONE')
        }}</span>
      </p>

      <div v-if="inboxOptions.length > 1" class="flex flex-col gap-1">
        <label class="text-sm font-medium text-n-slate-12">
          {{ t('ZBS_TEMPLATES.INBOX_LABEL') }}
        </label>
        <Select v-model="selectedInboxId" :options="inboxOptions" />
      </div>

      <div class="flex items-center justify-between gap-2">
        <span class="text-xs text-n-slate-11">{{ syncedAtLabel }}</span>
        <Button
          :label="t('ZBS_TEMPLATES.SYNC')"
          icon="i-lucide-refresh-cw"
          size="xs"
          slate
          faded
          type="button"
          :is-loading="isSyncing"
          @click="syncTemplates"
        />
      </div>

      <p
        v-if="!isLoading && !templates.length"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ t('ZBS_TEMPLATES.NO_TEMPLATES') }}
      </p>
      <div v-else class="flex flex-col gap-1">
        <label class="text-sm font-medium text-n-slate-12">
          {{ t('ZBS_TEMPLATES.TEMPLATE_LABEL') }}
        </label>
        <Select
          v-model="selectedTemplateId"
          :options="templateOptions"
          :placeholder="t('ZBS_TEMPLATES.TEMPLATE_PLACEHOLDER')"
          :disabled="isLoading"
        />
      </div>

      <div
        v-if="selectedTemplate"
        class="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-n-slate-11"
      >
        <span v-if="selectedTemplate.tag">
          {{ t('ZBS_TEMPLATES.TAG', { tag: selectedTemplate.tag }) }}
        </span>
        <span v-if="selectedTemplate.price">
          {{ t('ZBS_TEMPLATES.PRICE', { price: selectedTemplate.price }) }}
        </span>
        <a
          v-if="selectedTemplate.preview_url"
          :href="selectedTemplate.preview_url"
          target="_blank"
          rel="noopener noreferrer"
          class="text-n-blue-11 hover:underline"
        >
          {{ t('ZBS_TEMPLATES.PREVIEW') }}
        </a>
      </div>

      <div v-if="templateParams.length" class="flex flex-col gap-3">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('ZBS_TEMPLATES.PARAMS') }}
        </span>
        <Input
          v-for="param in templateParams"
          :key="param.name"
          v-model="templateData[param.name]"
          :label="param.require ? `${param.name} *` : param.name"
          :message="showValidation ? paramError(param) : ''"
          :message-type="showValidation && paramError(param) ? 'error' : 'info'"
        />
      </div>

      <p v-if="errorMessage" class="mb-0 text-sm text-n-ruby-11">
        {{ errorMessage }}
      </p>
    </div>
  </Dialog>
</template>
