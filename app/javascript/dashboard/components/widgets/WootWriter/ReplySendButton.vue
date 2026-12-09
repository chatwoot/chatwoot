<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useElementHover, useMagicKeys, useTimeoutFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useEmitter } from 'dashboard/composables/emitter';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { useKbd } from 'dashboard/composables/utils/useKbd';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { isComposing } from 'shared/helpers/KeyboardHelpers';
import { isApple } from 'shared/helpers/platform';
import { CMD_RESOLVE_CONVERSATION } from 'dashboard/helper/commandbar/events';
import wootConstants from 'dashboard/constants/globals';

import NextButton from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import ConversationResolveAttributesModal from 'dashboard/components-next/ConversationWorkflow/ConversationResolveAttributesModal.vue';

const props = defineProps({
  label: {
    type: String,
    default: '',
  },
  isNote: {
    type: Boolean,
    default: false,
  },
  disabled: {
    type: Boolean,
    default: false,
  },
  hasDraft: {
    type: Boolean,
    default: false,
  },
  canSendWithShortcut: {
    type: Boolean,
    default: false,
  },
  onSend: {
    type: Function,
    required: true,
  },
});

const RESOLVE_OFFER_DURATION = 5000;
const SHOWN_LABEL_CLASS =
  'grid-cols-[1fr] [transition:grid-template-columns_300ms_cubic-bezier(0.22,1,0.36,1),opacity_200ms_ease-out_100ms,filter_200ms_ease-out_100ms]';
const HIDDEN_LABEL_CLASS =
  'grid-cols-[0fr] opacity-0 blur-[2px] [transition:grid-template-columns_300ms_cubic-bezier(0.22,1,0.36,1),opacity_120ms_ease-out,filter_120ms_ease-out]';

const { t } = useI18n();
const store = useStore();
const currentChat = useMapGetter('getSelectedChat');
const { checkMissingAttributes } = useConversationRequiredAttributes();

const buttonRef = ref(null);
const attributesModalRef = ref(null);
const repliedConversationId = ref(null);
const latestReply = ref(null);
const isResolvingAfterSend = ref(false);

const isHovered = useElementHover(buttonRef);
const { shift, meta, control } = useMagicKeys();
const shortcut = useKbd(['$mod', 'shift', 'enter']);

const isResolved = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.RESOLVED
);

const offersResolve = computed(
  () =>
    !props.hasDraft &&
    !isResolved.value &&
    repliedConversationId.value === currentChat.value.id
);

const willAlsoResolve = computed(() => {
  if (props.disabled || isResolved.value || !shift.value) return false;
  const isModHeld = isApple() ? meta.value : control.value;
  return isHovered.value || (isModHeld && props.canSendWithShortcut);
});

const sendLabel = computed(() => {
  if (!willAlsoResolve.value) return props.label;
  return props.isNote
    ? t('CONVERSATION.REPLYBOX.CREATE_AND_RESOLVE')
    : t('CONVERSATION.REPLYBOX.SEND_AND_RESOLVE');
});

const color = computed(() => {
  if (offersResolve.value) return 'teal';
  return props.isNote ? 'amber' : 'blue';
});

const tooltip = computed(() => {
  if (props.disabled || offersResolve.value || isResolved.value) return '';
  return t('CONVERSATION.REPLYBOX.SEND_AND_RESOLVE_TIP', {
    shortcut: shortcut.value,
  });
});

const { start: startResolveOffer } = useTimeoutFn(
  () => {
    repliedConversationId.value = null;
  },
  RESOLVE_OFFER_DURATION,
  { immediate: false }
);

useEmitter(BUS_EVENTS.MESSAGE_SENT, async reply => {
  latestReply.value = reply;
  repliedConversationId.value = null;
  if (isResolvingAfterSend.value) return;
  const conversationId = currentChat.value.id;
  try {
    await reply;
  } catch {
    return;
  }
  if (reply !== latestReply.value) return;
  repliedConversationId.value = conversationId;
  startResolveOffer();
});

const sendThenResolve = async (customAttributes = null) => {
  const conversationId = currentChat.value.id;
  isResolvingAfterSend.value = true;

  try {
    const sent = await props.onSend();
    if (!sent) return;
  } catch {
    useAlert(t('CONVERSATION.REPLYBOX.SEND_AND_RESOLVE_FAILED'));
    return;
  } finally {
    isResolvingAfterSend.value = false;
  }

  await store.dispatch('toggleStatus', {
    conversationId,
    status: wootConstants.STATUS_TYPE.RESOLVED,
    customAttributes,
  });
  useAlert(t('CONVERSATION.CHANGE_STATUS'));
};

const sendAndResolve = () => {
  if (props.disabled) return;
  if (isResolved.value) {
    props.onSend();
    return;
  }

  const customAttributes = currentChat.value.custom_attributes || {};
  const { hasMissing, missing } = checkMissingAttributes(customAttributes);
  if (hasMissing) {
    attributesModalRef.value.open(missing, customAttributes);
    return;
  }
  sendThenResolve();
};

const resolveWithAttributes = ({ attributes }) => {
  sendThenResolve({ ...currentChat.value.custom_attributes, ...attributes });
};

watch(
  () => currentChat.value.id,
  () => attributesModalRef.value.close()
);

const resolve = () => emitter.emit(CMD_RESOLVE_CONVERSATION);

const onClick = event => {
  if (offersResolve.value) {
    const isSecondClickOfDoubleClick = event.detail > 1;
    if (!isSecondClickOfDoubleClick) resolve();
    return;
  }

  if (event.shiftKey) {
    sendAndResolve();
    return;
  }
  props.onSend();
};

useKeyboardEvents({
  '$mod+Shift+Enter': {
    action: event => {
      if (isComposing(event) || !props.canSendWithShortcut) return;
      if (offersResolve.value) {
        resolve();
        return;
      }
      sendAndResolve();
    },
    allowOnFocusedInput: true,
  },
});
</script>

<template>
  <NextButton
    ref="buttonRef"
    v-tooltip.top-end="tooltip"
    type="submit"
    sm
    :color="color"
    :variant="offersResolve ? 'faded' : 'solid'"
    :disabled="disabled && !offersResolve"
    class="overflow-hidden relative flex-shrink-0 duration-300"
    @click="onClick"
  >
    <span class="flex">
      <span
        class="grid motion-reduce:!transition-none"
        :class="offersResolve ? HIDDEN_LABEL_CLASS : SHOWN_LABEL_CLASS"
        :aria-hidden="offersResolve"
      >
        <span class="overflow-hidden whitespace-nowrap">{{ sendLabel }}</span>
      </span>
      <span
        class="grid motion-reduce:!transition-none"
        :class="offersResolve ? SHOWN_LABEL_CLASS : HIDDEN_LABEL_CLASS"
        :aria-hidden="!offersResolve"
      >
        <span
          class="flex overflow-hidden gap-1.5 items-center whitespace-nowrap"
        >
          <Icon icon="i-lucide-circle-check" class="size-4 flex-shrink-0" />
          {{ t('CONVERSATION.HEADER.RESOLVE_ACTION') }}
        </span>
      </span>
    </span>
    <Transition
      enter-active-class="ease-linear transition-[width] duration-[5000ms]"
      enter-from-class="w-full"
      enter-to-class="w-0"
    >
      <span
        v-if="offersResolve"
        class="absolute bottom-0 h-0.5 start-0 bg-n-teal-9"
      />
    </Transition>
  </NextButton>
  <ConversationResolveAttributesModal
    ref="attributesModalRef"
    @submit="resolveWithAttributes"
  />
</template>
