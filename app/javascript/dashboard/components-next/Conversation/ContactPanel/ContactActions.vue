<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';

import Button from 'dashboard/components-next/button/Button.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';
import VoiceCallButton from 'dashboard/components-next/Contacts/VoiceCallButton.vue';
import ContactMergeModal from 'dashboard/modules/contact/ContactMergeModal.vue';
import ContactDeleteModal from 'dashboard/modules/contact/ContactDeleteModal.vue';
import EditContact from 'dashboard/routes/dashboard/conversation/contact/EditContact.vue';
import ViewAllConversations from 'dashboard/routes/dashboard/conversation/contact/ViewAllConversations.vue';

defineProps({
  contact: { type: Object, required: true },
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const { isAdmin } = useAdmin();
const uiFlags = useMapGetter('contacts/getUIFlags');

const showEditModal = ref(false);
const mergeConfirmRef = ref(null);
const deleteConfirmRef = ref(null);

const menuItems = computed(() => [
  {
    label: t('CONTACT_PANEL.MERGE_CONTACT'),
    value: 'merge',
    action: 'merge',
    icon: 'i-lucide-merge',
    disabled: uiFlags.value.isMerging,
  },
  ...(isAdmin.value
    ? [
        {
          label: t('DELETE_CONTACT.BUTTON_LABEL'),
          value: 'delete',
          action: 'delete',
          icon: 'i-lucide-trash',
          disabled: uiFlags.value.isDeleting,
        },
      ]
    : []),
]);

const onMenuAction = ({ action }, hideMenu) => {
  hideMenu();
  if (action === 'merge') mergeConfirmRef.value.open();
  else deleteConfirmRef.value.open();
};
</script>

<template>
  <div class="flex flex-wrap items-center gap-1.5">
    <ComposeConversation :contact-id="String(contact.id)">
      <template #trigger>
        <Button
          faded
          slate
          sm
          icon="i-lucide-message-circle"
          :label="$t('CONVERSATION_SIDEBAR.PANEL.MESSAGE')"
        />
      </template>
    </ComposeConversation>
    <VoiceCallButton
      :phone="contact.phone_number"
      :contact-id="contact.id"
      :conversation-id="conversationId"
      icon="i-lucide-phone"
      :label="$t('CONTACT_PANEL.CALL')"
      sm
      faded
      slate
    />
    <div class="flex items-center ms-auto -me-1.5">
      <ViewAllConversations variant="ghost" icon="i-lucide-history" />
      <Button
        v-tooltip.top="$t('EDIT_CONTACT.BUTTON_LABEL')"
        ghost
        slate
        sm
        icon="i-lucide-pencil"
        @click="showEditModal = true"
      />
      <div class="relative flex">
        <Popover>
          <template #default="{ isOpen }">
            <Button
              v-tooltip.top="$t('CONVERSATION_SIDEBAR.PANEL.MORE_ACTIONS')"
              ghost
              slate
              sm
              icon="i-lucide-ellipsis"
              :class="{ 'bg-n-alpha-2': isOpen }"
            />
          </template>
          <template #content="{ hide }">
            <DropdownMenu
              :menu-items="menuItems"
              class="w-48 !static !shadow-none !outline-none origin-top motion-safe:animate-scale-in"
              @action="onMenuAction($event, hide)"
            />
          </template>
        </Popover>
        <ContactMergeModal
          ref="mergeConfirmRef"
          :primary-contact="contact"
          class="absolute inset-0 pointer-events-none"
        />
        <ContactDeleteModal
          v-if="isAdmin"
          ref="deleteConfirmRef"
          :contact="contact"
          class="absolute inset-0 pointer-events-none"
        />
      </div>
    </div>
    <EditContact
      :show="showEditModal"
      :contact="contact"
      @cancel="showEditModal = false"
    />
  </div>
</template>
