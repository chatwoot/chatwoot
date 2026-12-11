<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';

import AttributeSection from '../AttributeSection.vue';
import {
  CONVERSATION_ATTRIBUTES_ORDER_KEY,
  CONVERSATION_ATTRIBUTES_SHOW_ALL_KEY,
} from '../constants';
import { useSidebarConversation } from '../useSidebarConversation';
import { useSessionInfo } from '../useSessionInfo';

const store = useStore();
const { t } = useI18n();
const { currentChat, conversationId } = useSidebarConversation();
const { rows: sessionRows } = useSessionInfo();
const definitions = useMapGetter('attributes/getConversationAttributes');

const values = computed(() => currentChat.value.custom_attributes || {});

const save = async (customAttributes, successMessage, errorMessage) => {
  try {
    await store.dispatch('updateCustomAttributes', {
      conversationId: conversationId.value,
      customAttributes,
    });
    useAlert(successMessage);
  } catch (error) {
    useAlert(error?.response?.message || errorMessage);
  }
};

const onUpdate = (key, value) =>
  save(
    { ...values.value, [key]: value },
    t('CUSTOM_ATTRIBUTES.FORM.UPDATE.SUCCESS'),
    t('CUSTOM_ATTRIBUTES.FORM.UPDATE.ERROR')
  );

const onDelete = key => {
  const { [key]: removed, ...remaining } = values.value;
  return save(
    remaining,
    t('CUSTOM_ATTRIBUTES.FORM.DELETE.SUCCESS'),
    t('CUSTOM_ATTRIBUTES.FORM.DELETE.ERROR')
  );
};
</script>

<template>
  <AttributeSection
    :key="conversationId"
    :title="$t('CONVERSATION_SIDEBAR.PANEL.SECTIONS.CONVERSATION_INFO')"
    :definitions="definitions"
    :static-rows="sessionRows"
    :values="values"
    :order-key="CONVERSATION_ATTRIBUTES_ORDER_KEY"
    :show-unused-key="CONVERSATION_ATTRIBUTES_SHOW_ALL_KEY"
    @update="onUpdate"
    @delete="onDelete"
  />
</template>
