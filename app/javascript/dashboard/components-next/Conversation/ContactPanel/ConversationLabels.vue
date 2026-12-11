<script setup>
import { computed, ref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccount } from 'dashboard/composables/useAccount';
import { useConversationLabels } from 'dashboard/composables/useConversationLabels';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import SuggestionChip from 'dashboard/components-next/captain/classifier/SuggestionChip.vue';
import SuggestionSkeleton from 'dashboard/components-next/captain/classifier/SuggestionSkeleton.vue';

defineProps({
  suggestedLabels: { type: Array, default: () => [] },
  isSuggestionActive: { type: Boolean, default: false },
  isSuggesting: { type: Boolean, default: false },
});

const emit = defineEmits([
  'acceptSuggestion',
  'rejectSuggestion',
  'acceptAllSuggestions',
]);

const { isAdmin } = useAdmin();
const { accountScopedRoute } = useAccount();
const {
  activeLabels,
  inactiveLabels,
  addLabelToConversation,
  removeLabelFromConversation,
} = useConversationLabels();
const uiFlags = useMapGetter('conversationLabels/getUIFlags');

const popoverRef = ref(null);

useKeyboardEvents({
  KeyL: {
    action: () => popoverRef.value?.toggle(),
  },
});

const menuItems = computed(() =>
  inactiveLabels.value.map(label => ({
    label: label.title,
    value: label.id,
    action: 'add',
    thumbnail: { color: label.color },
    record: label,
  }))
);
</script>

<template>
  <div class="flex flex-wrap items-center gap-1 min-h-6">
    <Spinner v-if="uiFlags.isFetching" :size="16" class="text-n-slate-11" />
    <TransitionGroup
      v-else
      enter-active-class="motion-safe:animate-pop-in"
      leave-active-class="!absolute transition duration-150 ease-in"
      leave-to-class="opacity-0 scale-90"
      move-class="transition-transform duration-200"
    >
      <Label
        v-for="label in activeLabels"
        :key="label.id"
        :label="label"
        compact
        class="group/label relative max-w-full"
      >
        <template #action>
          <button
            v-tooltip.top="$t('CONVERSATION_SIDEBAR.PANEL.REMOVE_LABEL')"
            type="button"
            class="absolute inset-y-px end-px flex items-center ps-2.5 pe-1 rounded-e opacity-0 transition-opacity duration-150 bg-gradient-to-l rtl:bg-gradient-to-r from-n-label-color from-60% text-n-slate-11 hover:text-n-slate-12 group-hover/label:opacity-100 focus-visible:opacity-100"
            @click="removeLabelFromConversation(label.title)"
          >
            <Icon icon="i-lucide-x" class="size-3" />
          </button>
        </template>
      </Label>
    </TransitionGroup>

    <Popover ref="popoverRef" align="start">
      <template #default="{ isOpen }">
        <button
          v-tooltip.top="$t('CONTACT_PANEL.LABELS.CONVERSATION.ADD_BUTTON')"
          type="button"
          class="inline-flex items-center justify-center p-0 transition-[background-color,transform] duration-150 ease-out rounded-md size-6 outline-dashed outline-1 -outline-offset-1 outline-n-slate-6 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 active:scale-[0.97]"
          :class="{ 'bg-n-alpha-2': isOpen }"
          :aria-label="$t('CONTACT_PANEL.LABELS.CONVERSATION.ADD_BUTTON')"
        >
          <Icon icon="i-lucide-plus" class="size-3.5" />
        </button>
      </template>
      <template #content>
        <DropdownMenu
          :menu-items="menuItems"
          show-search
          class="w-64 !static !shadow-none !outline-none max-h-80 origin-top motion-safe:animate-scale-in"
          @action="addLabelToConversation($event.record)"
        >
          <template #thumbnail="{ item }">
            <span
              class="flex-shrink-0 rounded-sm size-2"
              :style="{ backgroundColor: item.thumbnail.color }"
            />
          </template>
          <template v-if="isAdmin" #footer>
            <router-link
              :to="accountScopedRoute('labels_list')"
              class="flex items-center h-8 gap-2 px-4 text-sm border-t border-n-weak text-n-blue-11 hover:bg-n-alpha-1"
            >
              <Icon icon="i-lucide-settings-2" class="size-3.5" />
              {{ $t('CONVERSATION_SIDEBAR.PANEL.MANAGE_LABELS') }}
            </router-link>
          </template>
        </DropdownMenu>
      </template>
    </Popover>

    <template v-if="isSuggestionActive">
      <template v-if="isSuggesting">
        <SuggestionSkeleton
          class="flex-1 h-6 rounded basis-12 max-w-20 animate-pop-in"
        />
        <SuggestionSkeleton
          class="flex-1 h-6 rounded basis-12 max-w-28 animate-pop-in [animation-delay:70ms]"
        />
      </template>
      <span
        v-else-if="!suggestedLabels.length"
        class="inline-flex items-center h-6 min-w-0 gap-1 text-xs text-n-slate-11 animate-fade-in-up"
      >
        <Icon
          icon="i-ph-sparkle-fill"
          class="flex-shrink-0 size-3 text-n-iris-9"
        />
        <span class="truncate">{{ $t('CONVERSATION.SUGGESTIONS.EMPTY') }}</span>
      </span>
      <template v-else>
        <SuggestionChip
          v-for="(label, index) in suggestedLabels"
          :key="label.id"
          class="!m-0"
          :title="label.title"
          :color="label.color"
          :index="index"
          @accept="emit('acceptSuggestion', label)"
          @reject="emit('rejectSuggestion', label)"
        />
        <button
          v-if="suggestedLabels.length > 1"
          type="button"
          class="inline-flex items-center h-6 gap-1 px-2 text-xs font-medium transition-all rounded text-n-iris-11 bg-n-iris-3 hover:bg-n-iris-4 hover:text-n-iris-12 active:scale-95 animate-pop-in [animation-delay:210ms]"
          @click="emit('acceptAllSuggestions')"
        >
          <Icon icon="i-lucide-check-check" />
          {{ $t('CONVERSATION.SUGGESTIONS.ACCEPT_ALL') }}
        </button>
      </template>
    </template>
  </div>
</template>
