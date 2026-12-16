<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';
import StripeAssistantAccessRow from './StripeAssistantAccessRow.vue';
import StripeRefundLimitsDialog from './StripeRefundLimitsDialog.vue';

const props = defineProps({
  assistants: { type: Array, required: true },
  defaultRefundLimits: { type: Object, default: null },
});

const emit = defineEmits(['saved']);

const CUSTOM_ACCESS = 'custom';

const { t } = useI18n();

const limitsDialogRef = ref(null);
const isSaving = ref(false);
const editingAssistantId = ref(null);
// A select keeps the option the admin picked even when nothing was saved, so
// the rows are drawn again from the saved values after a cancel or an error.
const renderKey = ref(0);

const save = async (assistantId, access, limits) => {
  isSaving.value = true;
  try {
    const { data } = await CaptainStripeSettingsAPI.updateAssistant(
      assistantId,
      { access, refund_limits: limits }
    );
    emit('saved', data);
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.SUCCESS'));
    return true;
  } catch {
    useAlert(t('STRIPE_INTEGRATION.CAPTAIN.API.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
    renderKey.value += 1;
  }
};

const editLimits = assistant => {
  editingAssistantId.value = assistant.id;
  limitsDialogRef.value.open(
    assistant.refund_limits || props.defaultRefundLimits
  );
};

const changeAccess = (assistant, access) => {
  if (access === CUSTOM_ACCESS) {
    editLimits(assistant);
    return;
  }

  save(assistant.id, access);
};

const saveLimits = async limits => {
  const isSaved = await save(editingAssistantId.value, CUSTOM_ACCESS, limits);
  if (isSaved) limitsDialogRef.value.close();
};

const resetRows = () => {
  renderKey.value += 1;
};
</script>

<template>
  <div
    class="flex flex-col w-full outline-1 outline outline-n-container rounded-xl bg-n-solid-2 divide-y divide-n-weak"
  >
    <div class="flex flex-col gap-2 items-start px-5 py-4">
      <h3 class="text-heading-2 text-n-slate-12">
        {{ t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.TITLE') }}
      </h3>
      <p class="mb-0 text-body-para text-n-slate-11">
        {{ t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NOTE') }}
      </p>
    </div>

    <StripeAssistantAccessRow
      v-for="assistant in assistants"
      :key="`${assistant.id}-${renderKey}`"
      :assistant="assistant"
      :has-default-refunds="!!defaultRefundLimits"
      :disabled="isSaving"
      @change="changeAccess(assistant, $event)"
      @edit-limits="editLimits(assistant)"
    />

    <StripeRefundLimitsDialog
      ref="limitsDialogRef"
      :is-saving="isSaving"
      @save="saveLimits"
      @close="resetRows"
    />
  </div>
</template>
