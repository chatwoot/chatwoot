<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import Draggable from 'vuedraggable';
import { useElementBounding, useTimeoutFn, useWindowSize } from '@vueuse/core';
import { vOnClickOutside } from '@vueuse/components';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useDropdownPosition } from 'dashboard/composables/useDropdownPosition';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { useMacros } from 'dashboard/composables/useMacros';
import { useMacroExecution } from 'dashboard/composables/useMacroExecution';
import { useOrderedMacros } from 'dashboard/composables/useOrderedMacros';

import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';
import ConversationResolveAttributesModal from 'dashboard/components-next/ConversationWorkflow/ConversationResolveAttributesModal.vue';
import { useSidebarConversation } from './useSidebarConversation';

const OPEN_DELAY_MS = 300;
const CLOSE_DELAY_MS = 150;
const PREVIEW_GAP_PX = 8;

const store = useStore();
const { accountScopedUrl } = useAccount();
const { conversationId } = useSidebarConversation();
const { orderedMacros } = useOrderedMacros();
const { resolveMacroActions } = useMacros();
const {
  executingMacroId,
  execute,
  submitPendingAttributes,
  dismissPendingAttributes,
} = useMacroExecution();

const uiFlags = useMapGetter('macros/getUIFlags');
const isRTL = useMapGetter('accounts/isRTL');

const triggerRef = ref(null);
const menuRef = ref(null);
const previewRef = ref(null);
const resolveAttributesModalRef = ref(null);
const isOpen = ref(false);
const isPinned = ref(false);
const searchQuery = ref('');
const preview = ref(null);

const { fixedPosition, updatePosition } = useDropdownPosition(
  triggerRef,
  menuRef,
  isOpen,
  { align: 'start' }
);
const menuBounds = useElementBounding(menuRef);
const { width: windowWidth, height: windowHeight } = useWindowSize();

const close = () => {
  isOpen.value = false;
  isPinned.value = false;
  preview.value = null;
  searchQuery.value = '';
};

const { start: closeSoon, stop: keepOpen } = useTimeoutFn(
  () => {
    if (!isPinned.value) close();
  },
  CLOSE_DELAY_MS,
  { immediate: false }
);

const open = async () => {
  keepOpen();
  if (isOpen.value) return;
  isOpen.value = true;
  await nextTick();
  updatePosition();
};

const openOnHover = () => {
  const isOtherPopoverOpen =
    !isOpen.value && !!document.querySelector('[data-popover-content]');
  if (!isOtherPopoverOpen) open();
};

const { start: openSoon, stop: cancelOpen } = useTimeoutFn(
  openOnHover,
  OPEN_DELAY_MS,
  { immediate: false }
);

const onTriggerLeave = () => {
  cancelOpen();
  closeSoon();
};

const toggle = () => {
  cancelOpen();
  if (isPinned.value) {
    close();
    return;
  }
  isPinned.value = true;
  open();
};

const isSearching = computed(() => !!searchQuery.value.trim());

const matchesSearch = macro =>
  macro.name.toLowerCase().includes(searchQuery.value.trim().toLowerCase());

const hasMatches = computed(() => orderedMacros.value.some(matchesSearch));

const { start: hidePreviewSoon, stop: keepPreview } = useTimeoutFn(
  () => {
    preview.value = null;
  },
  CLOSE_DELAY_MS,
  { immediate: false }
);

const showPreview = (macro, event) => {
  keepPreview();
  const { top, bottom } = event.currentTarget.getBoundingClientRect();
  preview.value = { macro, top, bottom };
};

const onPreviewEnter = () => {
  keepPreview();
  keepOpen();
};

const onPreviewLeave = () => {
  hidePreviewSoon();
  closeSoon();
};

const previewActions = computed(() =>
  preview.value ? resolveMacroActions(preview.value.macro) : []
);

const previewStyle = computed(() => {
  if (!preview.value) return {};
  const { top, bottom } = preview.value;
  const vertical =
    top > windowHeight.value / 2
      ? { bottom: `${windowHeight.value - bottom}px` }
      : { top: `${top}px` };
  const horizontal = isRTL.value
    ? { left: `${menuBounds.right.value + PREVIEW_GAP_PX}px` }
    : {
        right: `${windowWidth.value - menuBounds.left.value + PREVIEW_GAP_PX}px`,
      };
  return { ...vertical, ...horizontal };
});

const run = macro => {
  const pending = execute(macro, conversationId.value);
  if (!pending) return;
  close();
  resolveAttributesModalRef.value?.open(
    pending.missing,
    pending.customAttributes
  );
};

watch(executingMacroId, (macroId, previousMacroId) => {
  if (previousMacroId && !macroId) close();
});

useKeyboardEvents({
  Escape: { action: close, allowOnFocusedInput: true },
});

onMounted(() => {
  store.dispatch('macros/get');
});
</script>

<template>
  <button
    ref="triggerRef"
    type="button"
    class="inline-flex items-center h-7 max-w-full min-w-0 gap-1.5 px-2 -ms-2 text-sm rounded-lg outline-none transition-[background-color,transform] duration-150 ease-out hover:bg-n-alpha-2 active:scale-[0.97] focus-visible:ring-1 focus-visible:ring-n-brand"
    :class="{ 'bg-n-alpha-2': isOpen }"
    :aria-expanded="isOpen"
    @mouseenter="openSoon"
    @mouseleave="onTriggerLeave"
    @click="toggle"
  >
    <Icon icon="i-lucide-play" class="flex-shrink-0 size-3.5 text-n-slate-11" />
    <span class="min-w-0 truncate text-n-slate-11">
      {{ $t('CONVERSATION_SIDEBAR.PANEL.RUN_MACRO') }}
    </span>
    <span
      v-if="orderedMacros.length"
      class="flex-shrink-0 px-1.5 text-xs rounded tabular-nums bg-n-alpha-2 text-n-slate-11"
    >
      {{ orderedMacros.length }}
    </span>
  </button>

  <TeleportWithDirection to="body">
    <div
      v-if="isOpen"
      ref="menuRef"
      v-on-click-outside="[close, { ignore: [triggerRef, previewRef] }]"
      data-popover-content
      class="flex flex-col w-64 overflow-hidden border shadow-xl origin-top rounded-xl border-n-strong bg-n-alpha-3 backdrop-blur-[100px] motion-safe:animate-scale-in"
      :class="fixedPosition.class"
      :style="fixedPosition.style"
      @mouseenter="keepOpen"
      @mouseleave="closeSoon"
    >
      <div class="relative px-2 pt-2 shrink-0">
        <span
          class="absolute i-lucide-search size-3.5 top-4 start-5 text-n-slate-10"
        />
        <input
          v-model="searchQuery"
          type="search"
          :placeholder="$t('CONVERSATION_SIDEBAR.PANEL.SEARCH_MACROS')"
          class="reset-base w-full h-8 py-2 ps-9 pe-2 text-sm border-none rounded-lg outline-none bg-n-alpha-black2 dark:bg-n-solid-1 text-n-slate-12"
        />
      </div>

      <div v-if="uiFlags.isFetching" class="flex justify-center py-4">
        <Spinner :size="20" class="text-n-slate-11" />
      </div>
      <div
        v-else-if="!orderedMacros.length"
        class="flex flex-col items-start gap-2 p-3 text-sm text-n-slate-11"
      >
        {{ $t('MACROS.LIST.404') }}
        <router-link :to="accountScopedUrl('settings/macros')">
          <Button
            faded
            slate
            xs
            icon="i-lucide-plus"
            :label="$t('MACROS.HEADER_BTN_TXT')"
          />
        </router-link>
      </div>
      <template v-else>
        <Draggable
          v-model="orderedMacros"
          item-key="id"
          handle=".macro-handle"
          ghost-class="opacity-40"
          animation="150"
          :disabled="isSearching"
          class="flex flex-col min-h-0 p-2 overflow-y-auto"
          @start="preview = null"
          @mouseleave="hidePreviewSoon"
        >
          <template #item="{ element }">
            <div
              v-show="matchesSearch(element)"
              class="group/macro relative flex items-center flex-shrink-0 h-8 gap-1 pe-1 rounded-lg hover:bg-n-alpha-1 dark:hover:bg-n-alpha-2"
              @mouseenter="showPreview(element, $event)"
            >
              <Icon
                icon="i-lucide-grip-vertical"
                class="macro-handle flex-shrink-0 size-3.5 cursor-grab text-n-slate-9 transition-opacity duration-150"
                :class="
                  isSearching
                    ? 'invisible'
                    : 'opacity-0 group-hover/macro:opacity-100'
                "
              />
              <span class="flex-1 min-w-0 text-sm truncate text-n-slate-12">
                {{ element.name }}
              </span>
              <Button
                ghost
                blue
                xs
                icon="i-lucide-play"
                class="flex-shrink-0 transition-opacity duration-150"
                :class="{
                  'absolute end-1 opacity-0 group-hover/macro:static group-hover/macro:opacity-100 focus-visible:static focus-visible:opacity-100':
                    executingMacroId !== element.id,
                }"
                :label="$t('CONVERSATION_SIDEBAR.PANEL.RUN')"
                :is-loading="executingMacroId === element.id"
                :disabled="!!executingMacroId"
                @click="run(element)"
              />
            </div>
          </template>
        </Draggable>
        <p v-if="!hasMatches" class="px-4 pb-3 mb-0 text-sm text-n-slate-11">
          {{ $t('MACROS.LIST.404') }}
        </p>
      </template>
    </div>

    <div
      v-if="isOpen && preview"
      ref="previewRef"
      class="fixed z-[9999] w-72 max-h-[22.5rem] p-4 overflow-y-auto border shadow-lg rounded-xl border-n-weak bg-n-alpha-3 backdrop-blur-[100px] text-start motion-safe:animate-fade-in"
      :style="previewStyle"
      @mouseenter="onPreviewEnter"
      @mouseleave="onPreviewLeave"
    >
      <h6 class="mb-3 text-sm font-medium truncate text-n-slate-12">
        {{ preview.macro.name }}
      </h6>
      <ol class="flex flex-col m-0 list-none">
        <li
          v-for="(action, index) in previewActions"
          :key="index"
          class="group/step relative flex gap-2.5 pb-3 last:pb-0"
        >
          <span
            class="absolute w-px bottom-0.5 top-[1.375rem] start-2.5 bg-n-strong group-last/step:hidden"
          />
          <span
            class="flex items-center justify-center flex-shrink-0 text-xs font-medium rounded-full size-5 tabular-nums bg-n-alpha-2 text-n-slate-11"
          >
            {{ index + 1 }}
          </span>
          <div class="flex-1 min-w-0">
            <p class="mb-0 text-sm leading-5 text-n-slate-12">
              {{ $t(`MACROS.ACTIONS.${action.actionName}`) }}
            </p>
            <p
              v-if="action.actionValue"
              class="mt-0.5 mb-0 text-sm break-words line-clamp-4 text-n-slate-11"
            >
              {{ action.actionValue }}
            </p>
          </div>
        </li>
      </ol>
    </div>
  </TeleportWithDirection>

  <ConversationResolveAttributesModal
    ref="resolveAttributesModalRef"
    @submit="submitPendingAttributes"
    @close="dismissPendingAttributes"
  />
</template>
