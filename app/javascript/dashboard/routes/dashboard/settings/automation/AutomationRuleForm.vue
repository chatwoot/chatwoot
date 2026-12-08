<script setup>
import { ref, computed, h, shallowRef, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useConfig } from 'dashboard/composables/useConfig';
import { useOperators } from 'dashboard/components-next/filter/operators';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import {
  generateAutomationPayload,
  getActionIcon,
  getAttributes,
} from 'dashboard/helper/automationHelper';
import { getAttributeIcon } from 'dashboard/components-next/filter/helper/filterAttributeIcons';
import { provideDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';
import { isEmptyValue, validateAutomation } from 'dashboard/helper/validations';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import MonitorsAPI from 'dashboard/api/monitors';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { DURATION_UNITS } from 'dashboard/components-next/input/constants';
import {
  AUTOMATION_RULE_EVENTS,
  AUTOMATION_ACTION_TYPES,
  CAPTAIN_CONDITION,
  DEFAULT_DELAY_MINUTES,
} from './constants';
import AutomationRunTypeSelector from './components/AutomationRunTypeSelector.vue';
import AutomationWaitCondition from './components/AutomationWaitCondition.vue';
import AutomationInstantTrigger from './components/AutomationInstantTrigger.vue';
import AutomationMonitorSelect from './components/AutomationMonitorSelect.vue';
import AutomationActions from './components/AutomationActions.vue';
import { useAutomationRecommendations } from './useAutomationRecommendations';

const props = defineProps({
  mode: {
    type: String,
    required: true,
    validator: value => ['create', 'edit'].includes(value),
  },
  automationTypes: {
    type: Object,
    required: true,
  },
  getConditionDropdownValues: {
    type: Function,
    required: true,
  },
  getActionDropdownValues: {
    type: Function,
    required: true,
  },
  appendNewCondition: {
    type: Function,
    required: true,
  },
  appendNewAction: {
    type: Function,
    required: true,
  },
  removeFilter: {
    type: Function,
    required: true,
  },
  removeAction: {
    type: Function,
    required: true,
  },
  resetAction: {
    type: Function,
    required: true,
  },
  onEventChange: {
    type: Function,
    required: true,
  },
});

const emit = defineEmits(['save']);
const automation = defineModel('automation', { type: Object, default: null });

const INPUT_TYPE_MAP = {
  multi_select: 'multiSelect',
  search_select: 'searchSelect',
  plain_text: 'plainText',
  long_text: 'longText',
  multi_text: 'multiText',
  date: 'date',
};

const { t } = useI18n();
const { accountId, isCloudFeatureEnabled, isOnChatwootCloud } = useAccount();
const { isEnterprise } = useConfig();
const { operators } = useOperators();

provideDropdownTeleport();

const panelRef = ref(null);
const instantTriggerRef = useTemplateRef('instantTriggerRef');
const waitConditionRef = useTemplateRef('waitConditionRef');
const errors = ref({});
const monitorOptions = ref([]);
const monitorsError = ref(false);
const isOpen = ref(false);
const {
  run: runMonitors,
  abort: abortMonitors,
  isPending: monitorsLoading,
} = useAbortableRequest();

const isEditMode = computed(() => props.mode === 'edit');

const allowsDelayedExecution = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.DELAYED_AUTOMATIONS)
);
const allowsMonitorEvents = computed(
  () =>
    (isEnterprise || isOnChatwootCloud.value) &&
    isCloudFeatureEnabled(FEATURE_FLAGS.REPORTS) &&
    isCloudFeatureEnabled(FEATURE_FLAGS.CONVERSATION_MONITORS) &&
    isCloudFeatureEnabled(FEATURE_FLAGS.AUTOMATIONS)
);
const allowsCaptainConditions = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.CAPTAIN_CLASSIFIER)
);

// The wait lives here rather than in the wait section so that switching between the two run
// types doesn't discard a duration the user already typed in.
const isDelayed = ref(false);
const isSavedWait = ref(false);
const delayMinutes = ref(DEFAULT_DELAY_MINUTES);
const delayUnit = ref(DURATION_UNITS.HOURS);
const instantTriggerDraft = shallowRef(null);
const waitTriggerDraft = shallowRef(null);
const isSyncingDelayState = ref(false);
// Bumped on every open() so the wait section remounts and re-reads the rule it is given.
const waitSectionKey = ref(0);

const executionDelayInvalid = computed(
  () => isDelayed.value && !Number.isFinite(delayMinutes.value)
);

const statusOptions = computed(() =>
  (props.getConditionDropdownValues('status') || [])
    .filter(option => option.id !== 'all')
    .map(option => ({ value: option.id, label: option.name }))
);

const inboxOptions = computed(
  () => props.getConditionDropdownValues('inbox_id') || []
);

const cloneConditions = conditions => JSON.parse(JSON.stringify(conditions));

const captureTriggerDraft = () => {
  if (!automation.value) return null;

  return {
    eventName: automation.value.event_name,
    conditions: cloneConditions(automation.value.conditions),
  };
};

const restoreTriggerDraft = draft => {
  if (!automation.value || !draft) return;

  automation.value.event_name = draft.eventName;
  automation.value.conditions = cloneConditions(draft.conditions);
};

// Show the wait in the largest whole unit (240 min → 4 hours). The delay is passed in by open()
// rather than read from `automation`, whose model prop only settles a tick later.
const syncDelayState = executionDelay => {
  isSyncingDelayState.value = true;
  isDelayed.value = Boolean(executionDelay);
  isSyncingDelayState.value = false;
  isSavedWait.value = isEditMode.value && Boolean(executionDelay);
  const minutes = executionDelay || DEFAULT_DELAY_MINUTES;
  if (minutes % 1440 === 0) delayUnit.value = DURATION_UNITS.DAYS;
  else if (minutes % 60 === 0) delayUnit.value = DURATION_UNITS.HOURS;
  else delayUnit.value = DURATION_UNITS.MINUTES;
  delayMinutes.value = minutes;
  waitSectionKey.value += 1;

  // Drafts are captured when the run type actually changes, so they start empty: seeding them
  // here would read `automation` before its model prop settles and keep the previous rule.
  instantTriggerDraft.value = null;
  waitTriggerDraft.value = null;
};

watch(
  isDelayed,
  (nextIsDelayed, previousIsDelayed) => {
    if (isSyncingDelayState.value) return;

    const currentDraft = captureTriggerDraft();
    if (previousIsDelayed) waitTriggerDraft.value = currentDraft;
    else instantTriggerDraft.value = currentDraft;

    const nextDraft = nextIsDelayed
      ? waitTriggerDraft.value
      : instantTriggerDraft.value;
    restoreTriggerDraft(nextDraft);
    // A restored in-form wait draft must hydrate like a saved wait instead of being reset on mount.
    isSavedWait.value = nextIsDelayed && Boolean(nextDraft);
  },
  { flush: 'sync' }
);

watch([isDelayed, delayMinutes], () => {
  if (!automation.value || !allowsDelayedExecution.value) return;
  automation.value.execution_delay = isDelayed.value
    ? delayMinutes.value
    : null;
});

const titleKey = computed(() =>
  isEditMode.value ? 'AUTOMATION.EDIT.TITLE' : 'AUTOMATION.ADD.TITLE'
);
const cancelKey = computed(() =>
  isEditMode.value
    ? 'AUTOMATION.EDIT.CANCEL_BUTTON_TEXT'
    : 'AUTOMATION.ADD.CANCEL_BUTTON_TEXT'
);
const submitKey = computed(() =>
  isEditMode.value ? 'AUTOMATION.EDIT.SUBMIT' : 'AUTOMATION.ADD.SUBMIT'
);

const getTranslatedAttributes = (type, event) => {
  return getAttributes(type, event).map(attribute => {
    const skipTranslation =
      attribute.customAttributeType ||
      ['contact_custom_attribute', 'conversation_custom_attribute'].includes(
        attribute.key
      );
    return {
      ...attribute,
      name: skipTranslation
        ? attribute.name
        : t(`AUTOMATION.ATTRIBUTES.${attribute.name}`),
    };
  });
};

const eventName = computed(() => automation.value?.event_name);
const usesCaptainCondition = computed(() =>
  automation.value.conditions.some(
    condition => condition.attribute_key === CAPTAIN_CONDITION.key
  )
);

const filterTypes = computed(() => {
  const event = eventName.value;
  if (!event || !props.automationTypes[event]) return [];

  // A type the account can no longer use stays while the rule still has it, so the saved row
  // renders, but it cannot be picked again.
  const isUnavailable = attr =>
    attr.key === CAPTAIN_CONDITION.key && !allowsCaptainConditions.value;
  const attributes = getTranslatedAttributes(
    props.automationTypes,
    event
  ).filter(attr => !isUnavailable(attr) || usesCaptainCondition.value);

  return attributes.map(attr => {
    if (attr.disabled) {
      return { value: attr.key, label: attr.name, disabled: true };
    }

    const mappedInputType = INPUT_TYPE_MAP[attr.inputType] || 'plainText';
    const options = props.getConditionDropdownValues(attr.key) || [];

    const filterOperators = (attr.filterOperators || []).map(op => {
      const enriched = operators.value[op.value];
      if (enriched) return enriched;
      return {
        value: op.value,
        label: t(`FILTER.OPERATOR_LABELS.${op.value}`),
        hasInput: true,
        inputOverride: null,
        icon: h('span', { class: 'i-ph-equals-bold !text-n-blue-11' }),
      };
    });

    return {
      attributeKey: attr.key,
      value: attr.key,
      attributeName: attr.name,
      label: attr.name,
      icon: getAttributeIcon({
        attributeKey: attr.key,
        attributeDisplayType: attr.attributeDisplayType,
      }),
      inputType: mappedInputType,
      placeholder: attr.placeholder
        ? t(`AUTOMATION.CONDITION.PLACEHOLDERS.${attr.placeholder}`)
        : undefined,
      maxLength: attr.maxLength,
      options,
      filterOperators,
      dataType: 'text',
      attributeModel: attr.customAttributeType || 'standard',
      disabled: isUnavailable(attr),
    };
  });
});

// The events a new rule can be given from its name and description, each with its condition keys.
// A monitor event also needs a monitor, so it is never picked for the person.
const eventConditionKeys = computed(() =>
  Object.fromEntries(
    AUTOMATION_RULE_EVENTS.filter(event => event.key !== 'monitor_matched').map(
      event => [
        event.key,
        getAttributes(props.automationTypes, event.key)
          .filter(
            attr =>
              !attr.disabled &&
              (attr.key !== CAPTAIN_CONDITION.key ||
                allowsCaptainConditions.value)
          )
          .map(attr => attr.key),
      ]
    )
  )
);

// A new instant rule gets its event from the name and description until the person picks one themselves.
const eventChosen = ref(false);
// The rule's event and conditions before Captain first set the event, so the person can undo it. Null otherwise.
const eventBeforeRecommendation = ref(null);
const canSetEvent = computed(
  () => !isEditMode.value && !eventChosen.value && !isDelayed.value
);

const automationRuleEvents = computed(() =>
  AUTOMATION_RULE_EVENTS.filter(
    event =>
      event.key !== 'monitor_matched' ||
      allowsMonitorEvents.value ||
      automation.value?.event_name === 'monitor_matched'
  ).map(event => ({
    ...event,
    value: t(`AUTOMATION.EVENTS.${event.value}`),
  }))
);

const hasAutomationMutated = computed(() => {
  return Boolean(
    !isEmptyValue(automation.value?.conditions[0]?.values) ||
      automation.value?.actions[0]?.action_params?.length
  );
});

const automationActionTypes = computed(() => {
  const actionTypes = isCloudFeatureEnabled('sla')
    ? AUTOMATION_ACTION_TYPES
    : AUTOMATION_ACTION_TYPES.filter(({ key }) => key !== 'add_sla');

  return actionTypes.map(action => ({
    ...action,
    label: t(`AUTOMATION.ACTIONS.${action.label}`),
    icon: getActionIcon(action.key),
  }));
});

watch(
  () => automation.value,
  () => {
    if (Object.keys(errors.value).length) {
      errors.value = {};
    }
  },
  { deep: true }
);

const isConditionsValid = () =>
  (isDelayed.value ? waitConditionRef : instantTriggerRef).value?.validate() ??
  true;

const resetValidation = () => {
  errors.value = {};
  instantTriggerRef.value?.resetValidation();
  waitConditionRef.value?.resetValidation();
};

const syncCustomAttributeTypes = () => {
  automation.value.conditions.forEach(condition => {
    const filterType = filterTypes.value.find(
      ft => ft.attributeKey === condition.attribute_key
    );
    condition.custom_attribute_type =
      filterType?.attributeModel === 'standard'
        ? ''
        : filterType?.attributeModel || '';
  });
};

const fetchMonitors = async () => {
  if (!allowsMonitorEvents.value) {
    abortMonitors();
    monitorOptions.value = [];
    monitorsError.value = false;
    return;
  }
  const requestedAccount = accountId.value;
  monitorOptions.value = [];
  monitorsError.value = false;
  try {
    const pages = await runMonitors(async signal => {
      const firstPage = await MonitorsAPI.get(
        { active: 'true', page: 1 },
        signal
      );
      if (signal.aborted) return null;
      const pageCount = Math.ceil(firstPage.data.meta.total_count / 20);
      const remainingPages = await Promise.all(
        Array.from({ length: pageCount - 1 }, (_, index) =>
          MonitorsAPI.get({ active: 'true', page: index + 2 }, signal)
        )
      );
      return [firstPage, ...remainingPages];
    });
    if (!pages || requestedAccount !== accountId.value) return;
    monitorOptions.value = pages.flatMap(({ data }) =>
      data.payload.map(({ id, name }) => ({ id, name }))
    );
  } catch {
    monitorsError.value = true;
  }
};

function onInstantEventChange() {
  automation.value.monitor_id = null;
  props.onEventChange();
}

// An event change resets the conditions and the actions. A recommended event keeps them instead, so the
// rows the person sees do not change under them: actions do not depend on the event, and conditions stay
// when the new event offers them. The event's default row is used only when no condition is left.
const setRecommendedEvent = recommendedEvent => {
  if (automation.value.event_name === recommendedEvent) return;
  const { actions, conditions } = automation.value;
  eventBeforeRecommendation.value ??= {
    eventName: automation.value.event_name,
    conditions: cloneConditions(conditions),
  };
  const offeredKeys = eventConditionKeys.value[recommendedEvent] ?? [];
  const keptConditions = conditions.filter(condition =>
    offeredKeys.includes(condition.attribute_key)
  );
  automation.value.event_name = recommendedEvent;
  onInstantEventChange();
  automation.value.actions = actions;
  if (keptConditions.length) automation.value.conditions = keptConditions;
};

const {
  conditionRecommendations,
  actionRecommendations,
  applyConditionRecommendation,
  applyActionRecommendation,
  isRecommending,
  recommend,
  reset: resetRecommendations,
} = useAutomationRecommendations({
  automation,
  filterTypes,
  eventConditionKeys,
  canSetEvent,
  setEvent: setRecommendedEvent,
  actionTypes: automationActionTypes,
  getActionDropdownValues: props.getActionDropdownValues,
});

// The recommended conditions belong to an event, so an event the person picks asks again.
const onUserEventChange = () => {
  eventChosen.value = true;
  eventBeforeRecommendation.value = null;
  onInstantEventChange();
  recommend({ force: true });
};

// Puts back the event and conditions from before Captain set the event. That counts as the person's choice.
const undoRecommendedEvent = () => {
  const previous = eventBeforeRecommendation.value;
  automation.value.event_name = previous.eventName;
  automation.value.conditions = previous.conditions;
  automation.value.monitor_id = null;
  eventChosen.value = true;
  eventBeforeRecommendation.value = null;
  recommend({ force: true });
};

const open = (executionDelay = null) => {
  resetValidation();
  eventChosen.value = false;
  eventBeforeRecommendation.value = null;
  resetRecommendations();
  syncDelayState(executionDelay);
  isOpen.value = true;
  panelRef.value?.open();
  fetchMonitors();
};

const close = () => {
  resetValidation();
  panelRef.value?.close();
};

const onPanelClosed = () => {
  isOpen.value = false;
  abortMonitors();
};

watch([allowsMonitorEvents, accountId], () => {
  if (isOpen.value) fetchMonitors();
});

const emitSaveAutomation = () => {
  syncCustomAttributeTypes();
  const conditionsValid = isConditionsValid();
  errors.value = validateAutomation(automation.value);
  if (allowsDelayedExecution.value && executionDelayInvalid.value) {
    errors.value.execution_delay = true;
  }
  if (Object.keys(errors.value).length === 0 && conditionsValid) {
    const payload = generateAutomationPayload(automation.value);
    // The API rejects the param when the feature is off; existing values are kept server-side.
    if (!allowsDelayedExecution.value) delete payload.execution_delay;
    emit('save', payload, props.mode);
  }
};

defineExpose({ open, close });
</script>

<template>
  <SidePanel
    ref="panelRef"
    width="3xl"
    :title="$t(titleKey)"
    @close="onPanelClosed"
  >
    <div v-if="automation" class="flex flex-col w-full gap-6">
      <div class="flex flex-col">
        <woot-input
          v-model="automation.name"
          :label="$t('AUTOMATION.ADD.FORM.NAME.LABEL')"
          type="text"
          :class="{ error: errors.name }"
          :error="errors.name ? $t('AUTOMATION.ADD.FORM.NAME.ERROR') : ''"
          :placeholder="$t('AUTOMATION.ADD.FORM.NAME.PLACEHOLDER')"
        />
        <woot-input
          v-model="automation.description"
          :label="$t('AUTOMATION.ADD.FORM.DESC.LABEL')"
          type="text"
          :class="{ error: errors.description }"
          :error="
            errors.description ? $t('AUTOMATION.ADD.FORM.DESC.ERROR') : ''
          "
          :placeholder="$t('AUTOMATION.ADD.FORM.DESC.PLACEHOLDER')"
          @blur="recommend()"
        />
      </div>
      <AutomationRunTypeSelector
        v-if="
          allowsDelayedExecution && automation.event_name !== 'monitor_matched'
        "
        v-model="isDelayed"
      />
      <AutomationWaitCondition
        v-if="isDelayed"
        :key="waitSectionKey"
        ref="waitConditionRef"
        v-model:event-name="automation.event_name"
        v-model:conditions="automation.conditions"
        v-model:delay="delayMinutes"
        v-model:unit="delayUnit"
        :status-options="statusOptions"
        :inbox-options="inboxOptions"
        :filter-types="filterTypes"
        :remove-filter="removeFilter"
        :is-saved-wait="isSavedWait"
        :has-error="Boolean(errors.execution_delay)"
      />
      <AutomationInstantTrigger
        v-else
        ref="instantTriggerRef"
        v-model:event-name="automation.event_name"
        v-model:conditions="automation.conditions"
        :events="automationRuleEvents"
        :filter-types="filterTypes"
        :errors="errors"
        :show-reset-message="!isEditMode && hasAutomationMutated"
        :append-new-condition="appendNewCondition"
        :remove-filter="removeFilter"
        :on-event-change="onUserEventChange"
        :recommendations="conditionRecommendations"
        :apply-recommendation="applyConditionRecommendation"
        :event-set-by-captain="Boolean(eventBeforeRecommendation)"
        :captain-reading="isRecommending && canSetEvent"
        @undo-event="undoRecommendedEvent"
      >
        <AutomationMonitorSelect
          v-if="automation.event_name === 'monitor_matched'"
          v-model="automation.monitor_id"
          :options="monitorOptions"
          :selected-name="automation.monitor_name"
          :loading="monitorsLoading"
          :error="monitorsError"
          :invalid="Boolean(errors.monitor_id)"
          @retry="fetchMonitors"
        />
      </AutomationInstantTrigger>
      <AutomationActions
        v-model="automation.actions"
        :action-types="automationActionTypes"
        :get-action-dropdown-values="getActionDropdownValues"
        :files="automation.files"
        :show-file-name="isEditMode"
        :errors="errors"
        :append-new-action="appendNewAction"
        :remove-action="removeAction"
        :reset-action="resetAction"
        :recommendations="actionRecommendations"
        :apply-recommendation="applyActionRecommendation"
      />
    </div>
    <template #footer>
      <div class="flex flex-row justify-end w-full gap-2">
        <NextButton
          faded
          slate
          type="button"
          :label="$t(cancelKey)"
          @click="close"
        />
        <NextButton
          solid
          blue
          type="button"
          :label="$t(submitKey)"
          @click="emitSaveAutomation"
        />
      </div>
    </template>
  </SidePanel>
</template>
