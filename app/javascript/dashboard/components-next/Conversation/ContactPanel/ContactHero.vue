<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CompanyAPI from 'dashboard/api/companies';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import {
  DuplicateContactException,
  ExceptionWithMessage,
} from 'shared/helpers/CustomErrors';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import InlineInput from 'dashboard/components-next/inline-input/InlineInput.vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import SocialProfileLinks from 'dashboard/components-next/social-profiles/SocialProfileLinks.vue';
import ContactFieldRow from './ContactFieldRow.vue';
import ContactActions from './ContactActions.vue';
import {
  contactLocation,
  contactSocialProfiles,
  whatsappHandle,
} from './helpers';

const props = defineProps({
  contact: { type: Object, required: true },
  conversationId: { type: [Number, String], required: true },
});

const emit = defineEmits(['close']);

const store = useStore();
const { t } = useI18n();
const { accountId, accountScopedUrl } = useAccount();
const exactTimestamp = useExactTimestamp();
const isFeatureEnabledOnAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const additionalAttributes = computed(
  () => props.contact.additional_attributes || {}
);
const location = computed(() => contactLocation(additionalAttributes.value));
const socialProfiles = computed(() =>
  contactSocialProfiles(additionalAttributes.value)
);
const whatsapp = computed(() => whatsappHandle(additionalAttributes.value));

const hasCompaniesFeature = computed(() =>
  isFeatureEnabledOnAccount.value(accountId.value, FEATURE_FLAGS.COMPANIES)
);
const companyLink = computed(() =>
  hasCompaniesFeature.value && props.contact.company_id
    ? accountScopedUrl(`companies/${props.contact.company_id}`)
    : ''
);

const company = ref(null);

watch(
  () => (hasCompaniesFeature.value ? props.contact.company_id : null),
  async companyId => {
    company.value = null;
    if (!companyId) return;
    const { data } = await CompanyAPI.show(companyId);
    company.value = data.payload;
  },
  { immediate: true }
);

watch(
  () => props.contact.id,
  contactId => {
    if (contactId) store.dispatch('contacts/fetchContactableInbox', contactId);
  },
  { immediate: true }
);

const updateErrorMessage = error => {
  if (error instanceof DuplicateContactException) {
    if (error.contactErrorDetail) return error.contactErrorDetail;
    const invalidAttributes = Array.isArray(error.data) ? error.data : [];
    if (invalidAttributes.includes('email')) {
      return t('CONTACT_FORM.FORM.EMAIL_ADDRESS.DUPLICATE');
    }
    if (invalidAttributes.includes('phone_number')) {
      return t('CONTACT_FORM.FORM.PHONE_NUMBER.DUPLICATE');
    }
    return t('CONTACT_FORM.ERROR_MESSAGE');
  }
  if (error instanceof ExceptionWithMessage) return error.data;
  return error.message || t('CONTACT_FORM.ERROR_MESSAGE');
};

const updateContact = async attributes => {
  try {
    await store.dispatch('contacts/update', {
      id: props.contact.id,
      ...attributes,
    });
    useAlert(t('CONTACT_FORM.SUCCESS_MESSAGE'));
    await store.dispatch('contacts/fetchContactableInbox', props.contact.id);
  } catch (error) {
    useAlert(updateErrorMessage(error));
  }
};

const isEditingName = ref(false);
const editedName = ref('');

const startEditingName = () => {
  editedName.value = props.contact.name || '';
  isEditingName.value = true;
};

const saveName = () => {
  if (!isEditingName.value) return;
  isEditingName.value = false;
  const name = editedName.value.trim();
  if (name && name !== props.contact.name) updateContact({ name });
};

const bioRef = ref(null);
const isBioExpanded = ref(false);
const isBioClamped = ref(false);

watch(
  () => additionalAttributes.value.description,
  async () => {
    isBioExpanded.value = false;
    await nextTick();
    isBioClamped.value =
      !!bioRef.value && bioRef.value.scrollHeight > bioRef.value.clientHeight;
  },
  { immediate: true }
);
</script>

<template>
  <section class="flex flex-col gap-3 px-4 pt-4 pb-3.5">
    <div class="flex items-center gap-3">
      <Avatar
        :src="contact.thumbnail"
        :name="contact.name || ''"
        :status="contact.availability_status"
        :size="44"
        hide-offline-status
      />
      <div class="flex-1 min-w-0">
        <div class="group/name flex items-center min-w-0 gap-1.5">
          <InlineInput
            v-if="isEditingName"
            v-model="editedName"
            focus-on-mount
            custom-input-class="!text-base !font-medium"
            @enter-press="saveName"
            @escape-press="isEditingName = false"
            @blur="saveName"
          />
          <template v-else>
            <h3
              class="min-w-0 my-0 text-base font-medium truncate cursor-text text-n-slate-12"
              :title="$t('CONTACT_PANEL.CLICK_TO_EDIT')"
              @click="startEditingName"
            >
              {{ contact.name }}
            </h3>
            <Icon
              v-if="contact.created_at"
              v-tooltip.top="
                `${$t('CONTACT_PANEL.CREATED_AT_LABEL')} ${exactTimestamp(
                  contact.created_at
                )}`
              "
              icon="i-lucide-info"
              class="flex-shrink-0 size-3.5 text-n-slate-10 opacity-0 transition-opacity duration-150 group-hover/name:opacity-100"
            />
          </template>
          <div class="flex items-center flex-shrink-0 -my-1 ms-auto -me-1.5">
            <a
              :href="accountScopedUrl(`contacts/${contact.id}`)"
              target="_blank"
              rel="noopener nofollow noreferrer"
            >
              <Button
                v-tooltip.top="$t('CONVERSATION_SIDEBAR.PANEL.OPEN_CONTACT')"
                ghost
                slate
                sm
                icon="i-lucide-arrow-up-right"
              />
            </a>
            <Button
              v-tooltip.top="$t('CONVERSATION_SIDEBAR.PANEL.CLOSE')"
              ghost
              slate
              sm
              icon="i-lucide-x"
              @click="emit('close')"
            />
          </div>
        </div>
        <p
          v-if="additionalAttributes.company_name"
          class="flex items-center min-w-0 gap-1.5 mt-0.5 mb-0 text-sm text-n-slate-11"
        >
          <Avatar
            v-if="company?.avatar_url"
            :src="company.avatar_url"
            :name="company.name"
            :size="16"
            class="flex-shrink-0"
          />
          <Icon
            v-else
            icon="i-lucide-building-2"
            class="flex-shrink-0 size-3.5 text-n-slate-10"
          />
          <a
            v-if="companyLink"
            :href="companyLink"
            class="truncate !text-n-slate-11 hover:!text-n-blue-11"
          >
            {{ additionalAttributes.company_name }}
          </a>
          <span v-else class="truncate">
            {{ additionalAttributes.company_name }}
          </span>
        </p>
      </div>
    </div>

    <ContactActions :contact="contact" :conversation-id="conversationId" />

    <div class="flex flex-col">
      <ContactFieldRow
        icon="i-lucide-mail"
        :label="$t('CONTACT_PANEL.EMAIL_ADDRESS')"
        :value="contact.email"
        :href="contact.email ? `mailto:${contact.email}` : ''"
        :add-label="$t('CONVERSATION_SIDEBAR.PANEL.ADD_EMAIL')"
        editable
        copyable
        @update="value => updateContact({ email: value })"
      />
      <ContactFieldRow
        icon="i-lucide-phone"
        :label="$t('CONTACT_PANEL.PHONE_NUMBER')"
        :value="contact.phone_number"
        :href="contact.phone_number ? `tel:${contact.phone_number}` : ''"
        :add-label="$t('CONVERSATION_SIDEBAR.PANEL.ADD_PHONE')"
        editable
        copyable
        @update="value => updateContact({ phone_number: value })"
      />
      <ContactFieldRow
        v-if="whatsapp"
        icon="i-woot-whatsapp"
        :label="$t('CONTACT_PANEL.WHATSAPP_USERNAME')"
        :value="`@${whatsapp}`"
        copyable
      />
      <ContactFieldRow
        v-if="location.text"
        icon="i-lucide-map-pin"
        :label="$t('CONTACT_PANEL.LOCATION')"
        :value="location.text"
      >
        <Flag
          v-if="location.countryCode"
          :country="location.countryCode"
          class="flex-shrink-0 size-3.5"
        />
      </ContactFieldRow>
      <ContactFieldRow
        v-if="contact.identifier"
        icon="i-lucide-id-card"
        :label="$t('CONTACT_PANEL.IDENTIFIER')"
        :value="contact.identifier"
        copyable
      />
    </div>

    <div v-if="additionalAttributes.description">
      <p
        ref="bioRef"
        class="mb-0 text-sm break-words text-n-slate-11"
        :class="{ 'line-clamp-2': !isBioExpanded }"
      >
        {{ additionalAttributes.description }}
      </p>
      <Button
        v-if="isBioClamped"
        link
        slate
        xs
        :icon="isBioExpanded ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        :label="
          isBioExpanded
            ? $t('CONVERSATION_SIDEBAR.PANEL.LESS')
            : $t('CONVERSATION_SIDEBAR.PANEL.MORE')
        "
        @click="isBioExpanded = !isBioExpanded"
      />
    </div>

    <SocialProfileLinks :profiles="socialProfiles" />
  </section>
</template>
