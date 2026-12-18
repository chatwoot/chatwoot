<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import StripeAssistantAccessRow from './StripeAssistantAccessRow.vue';
import StripeRefundLimitsDialog from './StripeRefundLimitsDialog.vue';

const props = defineProps({
  assistants: { type: Array, required: true },
  defaultRefundLimits: { type: Object, default: null },
  expectedConnection: { type: Object, default: () => ({}) },
});

const emit = defineEmits(['saved', 'conflict']);

const CUSTOM_ACCESS = 'custom';

const { t } = useI18n();

const limitsDialogRef = ref(null);
const isSaving = ref(false);
const editingAssistantId = ref(null);
const editingRevision = ref(null);
const rowRefs = {};

const limitsTitle = computed(() => {
  const assistant = props.assistants.find(
    ({ id }) => id === editingAssistantId.value
  );
  return assistant
    ? t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.LIMITS_TITLE', {
        name: assistant.name,
      })
    : '';
});

const setRowRef = (assistantId, row) => {
  if (row) rowRefs[assistantId] = row;
  else delete rowRefs[assistantId];
};

// A select keeps the option the admin picked even when nothing was saved, so
// that one row goes back to its saved value after a cancel or an error.
const resetRow = async assistantId => {
  await nextTick();
  rowRefs[assistantId]?.reset();
};

const save = async (assistantId, access, limits, revision = null) => {
  isSaving.value = true;
  try {
    const payload = {
      ...props.expectedConnection,
      access,
      ...(limits !== undefined && { refund_limits: limits }),
      ...(revision && { expected_revision: revision }),
    };
    const { data } = await CaptainStripeSettingsAPI.updateAssistant(
      assistantId,
      payload
    );
    emit('saved', data);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.SUCCESS'));
    return 'saved';
  } catch (err) {
    if (err?.response?.status === 409) {
      emit('conflict', err.response.data?.settings);
      return 'conflict';
    }
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.ERROR'));
    return 'error';
  } finally {
    isSaving.value = false;
  }
};

const editLimits = assistant => {
  editingAssistantId.value = assistant.id;
  editingRevision.value =
    assistant.access === CUSTOM_ACCESS
      ? assistant.policy_revision || null
      : null;
  limitsDialogRef.value.open(
    assistant.refund_limits || props.defaultRefundLimits
  );
};

const changeAccess = async (assistant, access) => {
  const result = await save(assistant.id, access);
  if (result !== 'saved') resetRow(assistant.id);
};

const saveLimits = async limits => {
  const result = await save(
    editingAssistantId.value,
    CUSTOM_ACCESS,
    limits,
    editingRevision.value
  );
  if (result === 'saved' || result === 'conflict') {
    limitsDialogRef.value.close();
  }
};

const resetEditedRow = () => {
  resetRow(editingAssistantId.value);
  editingAssistantId.value = null;
  editingRevision.value = null;
};
</script>

<template>
  <div class="w-full">
    <SettingsToggleSection
      :header="t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.TITLE')"
      :description="t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NOTE')"
      hide-toggle
      compact
    >
      <template #editor>
        <div class="flex flex-col divide-y divide-n-weak">
          <StripeAssistantAccessRow
            v-for="assistant in assistants"
            :key="assistant.id"
            :ref="row => setRowRef(assistant.id, row)"
            :assistant="assistant"
            :has-default-refunds="!!defaultRefundLimits"
            :disabled="isSaving"
            @change="changeAccess(assistant, $event)"
            @edit-limits="editLimits(assistant)"
          />
        </div>
      </template>
    </SettingsToggleSection>

    <StripeRefundLimitsDialog
      ref="limitsDialogRef"
      :is-saving="isSaving"
      :title="limitsTitle"
      @save="saveLimits"
      @close="resetEditedRow"
    />
  </div>
</template>
