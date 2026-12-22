<script setup>
import { computed, onMounted, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import ZbsTemplatesAPI from 'dashboard/api/zbsTemplates';

import Select from 'dashboard/components-next/select/Select.vue';
import Input from 'dashboard/components-next/input/Input.vue';

const props = defineProps({
  // { inbox_id, template_id, template_data }; an edited rule passes it wrapped in an array.
  modelValue: { type: [Object, Array], default: null },
});

const emit = defineEmits(['update:modelValue']);

const { t } = useI18n();
const inboxes = useMapGetter('inboxes/getInboxes');

const initial = (Array.isArray(props.modelValue)
  ? props.modelValue[0]
  : props.modelValue) || { template_data: {} };

const state = reactive({
  inboxId: initial.inbox_id || '',
  templateId: initial.template_id || '',
  templateData: { ...(initial.template_data || {}) },
});
const templates = ref([]);

const inboxOptions = computed(() =>
  inboxes.value
    .filter(inbox => inbox.channel_type === INBOX_TYPES.ZALO_OA)
    .map(inbox => ({ value: inbox.id, label: inbox.name }))
);
const templateOptions = computed(() =>
  templates.value.map(template => ({
    value: template.id,
    label: template.name,
  }))
);
const templateParams = computed(
  () =>
    templates.value.find(template => template.id === state.templateId)
      ?.params || []
);

const emitValue = () => {
  emit('update:modelValue', {
    inbox_id: state.inboxId,
    template_id: state.templateId,
    template_data: state.templateData,
  });
};

const loadTemplates = async () => {
  templates.value = [];
  if (!state.inboxId) return;
  const { data } = await ZbsTemplatesAPI.getAll(state.inboxId);
  templates.value = data.templates || [];
};

const onInboxChange = () => {
  state.templateId = '';
  state.templateData = {};
  loadTemplates();
  emitValue();
};

const onTemplateChange = () => {
  state.templateData = {};
  emitValue();
};

watch(() => state.templateData, emitValue, { deep: true });

onMounted(loadTemplates);
</script>

<template>
  <div class="flex flex-col gap-2">
    <div class="flex flex-wrap items-center gap-2">
      <Select
        v-model="state.inboxId"
        :options="inboxOptions"
        :placeholder="t('AUTOMATION.ACTION.ZBS_INBOX_PLACEHOLDER')"
        @update:model-value="onInboxChange"
      />
      <Select
        v-model="state.templateId"
        :options="templateOptions"
        :disabled="!state.inboxId"
        :placeholder="t('AUTOMATION.ACTION.ZBS_TEMPLATE_PLACEHOLDER')"
        @update:model-value="onTemplateChange"
      />
    </div>
    <template v-if="templateParams.length">
      <span class="text-xs text-n-slate-11">
        {{ t('AUTOMATION.ACTION.ZBS_PARAMS_HINT') }}
      </span>
      <Input
        v-for="param in templateParams"
        :key="param.name"
        v-model="state.templateData[param.name]"
        size="sm"
        :label="param.require ? `${param.name} *` : param.name"
      />
    </template>
  </div>
</template>
