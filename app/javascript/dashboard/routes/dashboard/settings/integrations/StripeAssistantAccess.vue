<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import CaptainStripeSettingsAPI from 'dashboard/api/captain/stripeSettings';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider.js';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import StripeAssistantAccessRow from './StripeAssistantAccessRow.vue';
import StripeRefundLimitsDialog from './StripeRefundLimitsDialog.vue';

const props = defineProps({
  assistants: { type: Array, required: true },
  defaultRefundLimits: { type: Object, default: null },
  expectedConnection: { type: Object, default: () => ({}) },
});

const emit = defineEmits(['saved', 'conflict']);

const DEFAULT_ACCESS = 'default';
const CUSTOM_ACCESS = 'custom';

const { t } = useI18n();
const store = useStore();
const assistantRecords = useMapGetter('captainAssistants/getRecords');

provideDropdownTeleport();

const limitsDialogRef = ref(null);
const isSaving = ref(false);
const editingAssistantId = ref(null);
const editingRevision = ref(null);
const searchQuery = ref('');

const sortedAssistants = computed(() => [
  ...props.assistants.filter(({ access }) => access !== DEFAULT_ACCESS),
  ...props.assistants.filter(({ access }) => access === DEFAULT_ACCESS),
]);

const visibleAssistants = computed(() => {
  const query = searchQuery.value.trim().toLowerCase();
  if (!query) return sortedAssistants.value;

  return sortedAssistants.value.filter(({ name, inboxes }) =>
    [name, ...inboxes.map(inbox => inbox.name)].some(text =>
      text.toLowerCase().includes(query)
    )
  );
});

const avatarUrls = computed(() =>
  Object.fromEntries(
    assistantRecords.value.map(({ id, avatar_url: avatarUrl }) => [
      id,
      avatarUrl,
    ])
  )
);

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

const changeAccess = (assistant, access) => save(assistant.id, access);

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

const clearEditing = () => {
  editingAssistantId.value = null;
  editingRevision.value = null;
};

onMounted(() => {
  if (!assistantRecords.value.length) store.dispatch('captainAssistants/get');
});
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
        <div class="px-4 pt-3 pb-1.5">
          <Input
            v-model="searchQuery"
            type="search"
            size="sm"
            custom-input-class="!ps-11"
            :placeholder="t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.SEARCH')"
          >
            <template #prefix>
              <Icon
                icon="i-lucide-search"
                class="absolute z-10 -translate-y-1/2 size-4 text-n-slate-10 top-1/2 start-2"
              />
            </template>
          </Input>
        </div>
        <div class="flex overflow-y-auto flex-col pb-1.5 max-h-96">
          <StripeAssistantAccessRow
            v-for="assistant in visibleAssistants"
            :key="assistant.id"
            :assistant="assistant"
            :avatar-url="avatarUrls[assistant.id]"
            :has-default-refunds="!!defaultRefundLimits"
            :disabled="isSaving"
            @change="changeAccess(assistant, $event)"
            @edit-limits="editLimits(assistant)"
          />
          <p
            v-if="!visibleAssistants.length"
            class="px-4 py-1.5 mb-0 text-body-main text-n-slate-11"
          >
            {{ t('STRIPE_INTEGRATION.CAPTAIN.ASSISTANTS.NO_RESULTS') }}
          </p>
        </div>
      </template>
    </SettingsToggleSection>

    <StripeRefundLimitsDialog
      ref="limitsDialogRef"
      :is-saving="isSaving"
      :title="limitsTitle"
      @save="saveLimits"
      @close="clearEditing"
    />
  </div>
</template>
