<script setup>
import { reactive, computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useVuelidate } from '@vuelidate/core';
import { required, minLength } from '@vuelidate/validators';
import { useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import ZbsTemplatesAPI from 'dashboard/api/zbsTemplates';

import Input from 'dashboard/components-next/input/Input.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import TagMultiSelectComboBox from 'dashboard/components-next/combobox/TagMultiSelectComboBox.vue';

const emit = defineEmits(['submit', 'cancel']);

const { t } = useI18n();

const uiFlags = useMapGetter('campaigns/getUIFlags');
const labels = useMapGetter('labels/getLabels');
const inboxes = useMapGetter('inboxes/getInboxes');

const state = reactive({
  title: '',
  inboxId: null,
  templateId: '',
  templateData: {},
  scheduledAt: null,
  selectedAudience: [],
});

const templates = ref([]);
const isLoadingTemplates = ref(false);

const rules = {
  title: { required, minLength: minLength(1) },
  inboxId: { required },
  templateId: { required },
  scheduledAt: { required },
  selectedAudience: { required },
};

const v$ = useVuelidate(rules, state);

const isCreating = computed(() => uiFlags.value.isCreating);

const currentDateTime = computed(() => {
  const now = new Date();
  const localTime = new Date(now.getTime() - now.getTimezoneOffset() * 60000);
  return localTime.toISOString().slice(0, 16);
});

const inboxOptions = computed(() =>
  inboxes.value
    .filter(inbox => inbox.channel_type === INBOX_TYPES.ZALO_OA)
    .map(inbox => ({ value: inbox.id, label: inbox.name }))
);
const audienceList = computed(() =>
  labels.value.map(label => ({ value: label.id, label: label.title }))
);
const templateOptions = computed(() =>
  templates.value.map(template => ({
    value: template.id,
    label: template.name,
  }))
);
const selectedTemplate = computed(() =>
  templates.value.find(template => template.id === state.templateId)
);
const templateParams = computed(() => selectedTemplate.value?.params || []);

const missingParam = param =>
  param.require && !(state.templateData[param.name] || '').trim();

const errorIf = (field, message) => (v$.value[field].$error ? message : '');

const formErrors = computed(() => ({
  title: errorIf('title', t('CAMPAIGN.ZBS.CREATE.FORM.TITLE.ERROR')),
  inbox: errorIf('inboxId', t('CAMPAIGN.ZBS.CREATE.FORM.INBOX.ERROR')),
  template: errorIf('templateId', t('CAMPAIGN.ZBS.CREATE.FORM.TEMPLATE.ERROR')),
  scheduledAt: errorIf(
    'scheduledAt',
    t('CAMPAIGN.ZBS.CREATE.FORM.SCHEDULED_AT.ERROR')
  ),
  audience: errorIf(
    'selectedAudience',
    t('CAMPAIGN.ZBS.CREATE.FORM.AUDIENCE.ERROR')
  ),
}));

const isSubmitDisabled = computed(
  () => v$.value.$invalid || templateParams.value.some(missingParam)
);

watch(
  () => state.inboxId,
  async inboxId => {
    templates.value = [];
    state.templateId = '';
    if (!inboxId) return;
    isLoadingTemplates.value = true;
    try {
      const { data } = await ZbsTemplatesAPI.getAll(inboxId);
      templates.value = data.templates || [];
    } finally {
      isLoadingTemplates.value = false;
    }
  }
);
watch(
  () => state.templateId,
  () => {
    state.templateData = {};
  }
);

const handleCancel = () => emit('cancel');

const handleSubmit = async () => {
  const isFormValid = await v$.value.$validate();
  if (!isFormValid || templateParams.value.some(missingParam)) return;

  emit('submit', {
    title: state.title,
    message: selectedTemplate.value.name,
    inbox_id: state.inboxId,
    scheduled_at: new Date(state.scheduledAt).toISOString(),
    audience: state.selectedAudience.map(id => ({ id, type: 'Label' })),
    template_params: {
      template_id: state.templateId,
      template_data: state.templateData,
    },
  });
  handleCancel();
};
</script>

<template>
  <form class="flex flex-col gap-4" @submit.prevent="handleSubmit">
    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CAMPAIGN.ZBS.CREATE.WINDOW_NOTE') }}
    </p>

    <Input
      v-model="state.title"
      :label="t('CAMPAIGN.ZBS.CREATE.FORM.TITLE.LABEL')"
      :placeholder="t('CAMPAIGN.ZBS.CREATE.FORM.TITLE.PLACEHOLDER')"
      :message="formErrors.title"
      :message-type="formErrors.title ? 'error' : 'info'"
    />

    <div class="flex flex-col gap-1">
      <label for="inbox" class="mb-0.5 text-sm font-medium text-n-slate-12">
        {{ t('CAMPAIGN.ZBS.CREATE.FORM.INBOX.LABEL') }}
      </label>
      <ComboBox
        id="inbox"
        v-model="state.inboxId"
        :options="inboxOptions"
        :has-error="!!formErrors.inbox"
        :placeholder="t('CAMPAIGN.ZBS.CREATE.FORM.INBOX.PLACEHOLDER')"
        :message="formErrors.inbox"
        class="[&>div>button]:bg-n-alpha-black2"
      />
    </div>

    <div v-if="state.inboxId" class="flex flex-col gap-1">
      <label for="template" class="mb-0.5 text-sm font-medium text-n-slate-12">
        {{ t('CAMPAIGN.ZBS.CREATE.FORM.TEMPLATE.LABEL') }}
      </label>
      <p
        v-if="!isLoadingTemplates && !templates.length"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ t('CAMPAIGN.ZBS.CREATE.FORM.TEMPLATE.EMPTY') }}
      </p>
      <ComboBox
        v-else
        id="template"
        v-model="state.templateId"
        :options="templateOptions"
        :disabled="isLoadingTemplates"
        :has-error="!!formErrors.template"
        :placeholder="t('CAMPAIGN.ZBS.CREATE.FORM.TEMPLATE.PLACEHOLDER')"
        :message="formErrors.template"
        class="[&>div>button]:bg-n-alpha-black2"
      />
    </div>

    <div v-if="templateParams.length" class="flex flex-col gap-3">
      <div class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CAMPAIGN.ZBS.CREATE.FORM.PARAMS.LABEL') }}
        </span>
        <span class="text-xs text-n-slate-11">
          {{ t('CAMPAIGN.ZBS.CREATE.FORM.PARAMS.HINT') }}
        </span>
      </div>
      <Input
        v-for="param in templateParams"
        :key="param.name"
        v-model="state.templateData[param.name]"
        :label="param.require ? `${param.name} *` : param.name"
      />
    </div>

    <div class="flex flex-col gap-1">
      <label for="audience" class="mb-0.5 text-sm font-medium text-n-slate-12">
        {{ t('CAMPAIGN.ZBS.CREATE.FORM.AUDIENCE.LABEL') }}
      </label>
      <TagMultiSelectComboBox
        v-model="state.selectedAudience"
        :options="audienceList"
        :label="t('CAMPAIGN.ZBS.CREATE.FORM.AUDIENCE.LABEL')"
        :placeholder="t('CAMPAIGN.ZBS.CREATE.FORM.AUDIENCE.PLACEHOLDER')"
        :has-error="!!formErrors.audience"
        :message="formErrors.audience"
        class="[&>div>button]:bg-n-alpha-black2"
      />
    </div>

    <Input
      v-model="state.scheduledAt"
      :label="t('CAMPAIGN.ZBS.CREATE.FORM.SCHEDULED_AT.LABEL')"
      type="datetime-local"
      :min="currentDateTime"
      :placeholder="t('CAMPAIGN.ZBS.CREATE.FORM.SCHEDULED_AT.PLACEHOLDER')"
      :message="formErrors.scheduledAt"
      :message-type="formErrors.scheduledAt ? 'error' : 'info'"
    />

    <div class="flex items-center justify-between w-full gap-3">
      <Button
        variant="faded"
        color="slate"
        type="button"
        :label="t('CAMPAIGN.ZBS.CREATE.FORM.BUTTONS.CANCEL')"
        class="w-full bg-n-alpha-2 text-n-blue-11 hover:bg-n-alpha-3"
        @click="handleCancel"
      />
      <Button
        :label="t('CAMPAIGN.ZBS.CREATE.FORM.BUTTONS.CREATE')"
        class="w-full"
        type="submit"
        :is-loading="isCreating"
        :disabled="isCreating || isSubmitDisabled"
      />
    </div>
  </form>
</template>
