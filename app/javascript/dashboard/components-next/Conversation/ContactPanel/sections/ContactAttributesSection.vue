<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';

import AttributeSection from '../AttributeSection.vue';
import {
  CONTACT_ATTRIBUTES_ORDER_KEY,
  CONTACT_ATTRIBUTES_SHOW_ALL_KEY,
} from '../constants';
import { useSidebarConversation } from '../useSidebarConversation';

const store = useStore();
const { t } = useI18n();
const { contactId, contact } = useSidebarConversation();
const definitions = useMapGetter('attributes/getContactAttributes');

const values = computed(() => contact.value.custom_attributes || {});

const onUpdate = async (key, value) => {
  try {
    await store.dispatch('contacts/update', {
      id: contactId.value,
      customAttributes: { [key]: value },
    });
    useAlert(t('CUSTOM_ATTRIBUTES.FORM.UPDATE.SUCCESS'));
  } catch (error) {
    useAlert(
      error?.response?.message || t('CUSTOM_ATTRIBUTES.FORM.UPDATE.ERROR')
    );
  }
};

const onDelete = async key => {
  try {
    await store.dispatch('contacts/deleteCustomAttributes', {
      id: contactId.value,
      customAttributes: [key],
    });
    useAlert(t('CUSTOM_ATTRIBUTES.FORM.DELETE.SUCCESS'));
  } catch (error) {
    useAlert(
      error?.response?.message || t('CUSTOM_ATTRIBUTES.FORM.DELETE.ERROR')
    );
  }
};
</script>

<template>
  <AttributeSection
    :key="contactId"
    :title="$t('CONVERSATION_SIDEBAR.PANEL.SECTIONS.CONTACT_ATTRIBUTES')"
    :definitions="definitions"
    :values="values"
    :order-key="CONTACT_ATTRIBUTES_ORDER_KEY"
    :show-unused-key="CONTACT_ATTRIBUTES_SHOW_ALL_KEY"
    @update="onUpdate"
    @delete="onDelete"
  />
</template>
