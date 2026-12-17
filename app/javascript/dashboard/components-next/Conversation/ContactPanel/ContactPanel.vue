<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import Draggable from 'vuedraggable';
import { useIntersectionObserver } from '@vueuse/core';
import {
  useFunctionGetter,
  useMapGetter,
  useStore,
} from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ShopifyOrdersList from 'dashboard/components/widgets/conversation/ShopifyOrdersList.vue';
import StripeCustomer from 'dashboard/components/widgets/conversation/StripeCustomer.vue';
import ContactHero from './ContactHero.vue';
import ConversationProperties from './ConversationProperties.vue';
import PanelSection from './PanelSection.vue';
import PinnedNotes from './PinnedNotes.vue';
import ConversationInfoSection from './sections/ConversationInfoSection.vue';
import ContactAttributesSection from './sections/ContactAttributesSection.vue';
import NotesSection from './sections/NotesSection.vue';
import HistorySection from './sections/HistorySection.vue';
import AttachmentsSection from './sections/AttachmentsSection.vue';
import LinearSection from './sections/LinearSection.vue';
import { COLLAPSED_SECTIONS_KEY, PANEL_SECTIONS } from './constants';
import { reorderWithinSlots } from './helpers';
import { useSidebarConversation } from './useSidebarConversation';

const store = useStore();
const { isCloudFeatureEnabled } = useAccount();
const {
  uiSettings,
  updateUISettings,
  conversationSidebarItemsOrder,
  isOnExpandedLayout,
} = useUISettings();
const { conversationId, contactId, contact } = useSidebarConversation();

const linearIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'linear'
);
const shopifyIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'shopify'
);
const stripeIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'stripe'
);
const appliedContactFilter = useMapGetter('getAppliedContactFilter');

const isListScopedToContact = computed(
  () =>
    !isOnExpandedLayout.value &&
    appliedContactFilter.value?.id === contactId.value
);

const availableSections = computed(() => ({
  [PANEL_SECTIONS.CONVERSATION_INFO]: true,
  [PANEL_SECTIONS.CONTACT_ATTRIBUTES]: true,
  [PANEL_SECTIONS.CONTACT_NOTES]: true,
  [PANEL_SECTIONS.SHARED_FILES]: true,
  [PANEL_SECTIONS.PREVIOUS_CONVERSATION]:
    !!contact.value.id && !isListScopedToContact.value,
  [PANEL_SECTIONS.LINEAR_ISSUES]:
    isCloudFeatureEnabled(FEATURE_FLAGS.LINEAR) &&
    !!linearIntegration.value?.id,
  [PANEL_SECTIONS.STRIPE_CUSTOMER]:
    isCloudFeatureEnabled(FEATURE_FLAGS.STRIPE) &&
    !!stripeIntegration.value?.enabled,
  [PANEL_SECTIONS.SHOPIFY_ORDERS]: !!shopifyIntegration.value?.enabled,
}));

const sections = computed(() =>
  conversationSidebarItemsOrder.value.filter(
    ({ name }) => availableSections.value[name]
  )
);

const saveOrder = reordered => {
  updateUISettings({
    conversation_sidebar_items_order: reorderWithinSlots(
      conversationSidebarItemsOrder.value,
      reordered.map(({ name }) => name)
    ),
  });
};

const collapsedSections = computed(
  () => uiSettings.value[COLLAPSED_SECTIONS_KEY] ?? []
);

const isCollapsed = name => collapsedSections.value.includes(name);

const toggleSection = name => {
  updateUISettings({
    [COLLAPSED_SECTIONS_KEY]: isCollapsed(name)
      ? collapsedSections.value.filter(section => section !== name)
      : [...collapsedSections.value, name],
  });
};

const sectionState = name => ({
  isCollapsed: isCollapsed(name),
  onToggle: () => toggleSection(name),
});

const closePanel = () => {
  updateUISettings({
    is_contact_sidebar_open: false,
    is_copilot_panel_open: false,
  });
};

const nameRowEndRef = ref(null);
const isNameRowVisible = ref(true);

useIntersectionObserver(nameRowEndRef, ([entry]) => {
  isNameRowVisible.value = entry.isIntersecting;
});

watch(
  contactId,
  id => {
    if (!id) return;
    store.dispatch('contacts/show', { id });
    store.dispatch('contactNotes/get', { contactId: id });
  },
  { immediate: true }
);

onMounted(() => {
  store.dispatch('attributes/get', 0);
  store.dispatch('integrations/get');
});
</script>

<template>
  <div class="self-start w-full pb-8">
    <div class="sticky top-0 z-10 h-0">
      <div
        class="absolute inset-x-0 top-0 flex items-center gap-2 px-4 border-b h-11 border-n-weak bg-n-surface-2 transition-[transform,opacity] duration-200 ease-out"
        :class="{
          '-translate-y-full opacity-0 pointer-events-none': isNameRowVisible,
        }"
        :inert="isNameRowVisible"
      >
        <Avatar
          :src="contact.thumbnail"
          :name="contact.name || ''"
          :size="24"
        />
        <span
          class="flex-1 min-w-0 text-sm font-medium truncate text-n-slate-12"
        >
          {{ contact.name }}
        </span>
        <Button
          v-tooltip.top="$t('CONVERSATION_SIDEBAR.PANEL.CLOSE')"
          ghost
          slate
          sm
          icon="i-lucide-x"
          class="-me-1.5"
          @click="closePanel"
        />
      </div>
    </div>

    <div class="relative">
      <ContactHero
        :contact="contact"
        :conversation-id="conversationId"
        @close="closePanel"
      />
      <div ref="nameRowEndRef" class="absolute h-px top-14 inset-x-0" />
    </div>
    <PinnedNotes />

    <ConversationProperties />

    <Draggable
      :model-value="sections"
      item-key="name"
      handle=".section-handle"
      ghost-class="opacity-40"
      animation="200"
      @update:model-value="saveOrder"
    >
      <template #item="{ element }">
        <ConversationInfoSection
          v-if="element.name === PANEL_SECTIONS.CONVERSATION_INFO"
          v-bind="sectionState(element.name)"
        />
        <ContactAttributesSection
          v-else-if="element.name === PANEL_SECTIONS.CONTACT_ATTRIBUTES"
          v-bind="sectionState(element.name)"
        />
        <NotesSection
          v-else-if="element.name === PANEL_SECTIONS.CONTACT_NOTES"
          v-bind="sectionState(element.name)"
        />
        <AttachmentsSection
          v-else-if="element.name === PANEL_SECTIONS.SHARED_FILES"
          v-bind="sectionState(element.name)"
        />
        <HistorySection
          v-else-if="element.name === PANEL_SECTIONS.PREVIOUS_CONVERSATION"
          v-bind="sectionState(element.name)"
        />
        <LinearSection
          v-else-if="element.name === PANEL_SECTIONS.LINEAR_ISSUES"
          :is-connected="!!linearIntegration.enabled"
          v-bind="sectionState(element.name)"
        />
        <PanelSection
          v-else-if="element.name === PANEL_SECTIONS.STRIPE_CUSTOMER"
          :title="$t('STRIPE_INTEGRATION.TITLE')"
          v-bind="sectionState(element.name)"
        >
          <StripeCustomer
            v-if="!isCollapsed(element.name)"
            class="-mx-4"
            :conversation-id="conversationId"
            :contact-email="contact.email"
          />
        </PanelSection>
        <PanelSection
          v-else-if="element.name === PANEL_SECTIONS.SHOPIFY_ORDERS"
          :title="$t('CONVERSATION_SIDEBAR.ACCORDION.SHOPIFY_ORDERS')"
          v-bind="sectionState(element.name)"
        >
          <ShopifyOrdersList class="-mx-4" :contact-id="contactId" />
        </PanelSection>
      </template>
    </Draggable>
  </div>
</template>
