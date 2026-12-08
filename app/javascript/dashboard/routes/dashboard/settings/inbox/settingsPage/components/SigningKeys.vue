<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { dateFormat } from 'shared/helpers/timeHelper';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import InboxesAPI from 'dashboard/api/inboxes';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  inbox: {
    type: Object,
    required: true,
  },
});

// Two keys can be added on the same day, so the time tells the older one apart
const KEY_DATE_FORMAT = 'MMM d, yyyy, h:mm a';

const { t } = useI18n();
const { isCloudFeatureEnabled } = useAccount();

const signingKeys = ref([]);
const isFetching = ref(false);
const isCreating = ref(false);
const isDeleting = ref(false);
// The server returns a key's full secret only when it creates the key
const newSigningKey = ref(null);
const keyToDelete = ref(null);
const deleteDialogRef = ref(null);

const isEnabled = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.SIGNED_IDENTITY)
);

// The website inbox groups its identity settings in toggle sections, and the API inbox uses field sections
const isWebWidget = computed(
  () => props.inbox.channel_type === INBOX_TYPES.WEB
);

const section = computed(() => {
  const title = t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.TITLE');
  const description = t(
    'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DESCRIPTION'
  );

  if (isWebWidget.value) {
    return {
      component: SettingsToggleSection,
      props: { header: title, description, hideToggle: true },
      slot: 'editor',
    };
  }
  return {
    component: SettingsFieldSection,
    props: { label: title, helpText: description, alignTop: true },
    slot: 'default',
  };
});

const fetchSigningKeys = async () => {
  isFetching.value = true;
  try {
    const { data } = await InboxesAPI.getSigningKeys(props.inbox.id);
    signingKeys.value = data.payload;
  } catch (error) {
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.FETCH_ERROR'));
  } finally {
    isFetching.value = false;
  }
};

const createSigningKey = async () => {
  isCreating.value = true;
  try {
    const { data } = await InboxesAPI.createSigningKey(props.inbox.id);
    newSigningKey.value = data;
    await fetchSigningKeys();
  } catch (error) {
    useAlert(
      error?.response?.data?.message ||
        t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.ERROR')
    );
  } finally {
    isCreating.value = false;
  }
};

const copyNewSecret = async () => {
  try {
    await copyTextToClipboard(newSigningKey.value.secret);
    useAlert(t('COMPONENTS.CODE.COPY_SUCCESSFUL'));
  } catch (error) {
    useAlert(t('COMPONENTS.CODE.COPY_ERROR'));
  }
};

const confirmDelete = signingKey => {
  keyToDelete.value = signingKey;
  deleteDialogRef.value.open();
};

const deleteSigningKey = async () => {
  isDeleting.value = true;
  try {
    await InboxesAPI.deleteSigningKey(props.inbox.id, keyToDelete.value.id);
    // A deleted key no longer signs anything, so its secret is not worth copying
    if (newSigningKey.value?.id === keyToDelete.value.id) {
      newSigningKey.value = null;
    }
    deleteDialogRef.value.close();
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.SUCCESS'));
    await fetchSigningKeys();
  } catch (error) {
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.ERROR'));
  } finally {
    isDeleting.value = false;
  }
};

// The settings page keeps this component when the admin opens another inbox
watch(
  () => props.inbox.id,
  () => {
    newSigningKey.value = null;
    signingKeys.value = [];
    if (isEnabled.value) fetchSigningKeys();
  },
  { immediate: true }
);
</script>

<!-- A wrapper would take a slot in the parent's spacing even when the feature is off -->
<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <component :is="section.component" v-if="isEnabled" v-bind="section.props">
    <template #[section.slot]>
      <div class="flex flex-col gap-3 w-full">
        <div
          v-if="newSigningKey"
          class="flex flex-col gap-2 p-3 rounded-xl border border-n-amber-4 bg-n-amber-3"
        >
          <p class="mb-0 text-body-main text-n-slate-12">
            {{
              $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.TITLE')
            }}
          </p>
          <p class="mb-0 text-label-small text-n-slate-11">
            {{
              $t(
                'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DESCRIPTION'
              )
            }}
          </p>
          <div class="flex gap-2 items-center">
            <code
              class="flex-1 min-w-0 px-3 py-1.5 rounded-lg bg-n-alpha-black2 text-n-slate-12 break-all"
            >
              {{ newSigningKey.secret }}
            </code>
            <NextButton
              slate
              outline
              sm
              type="button"
              icon="i-lucide-copy"
              class="shrink-0"
              :label="
                $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.COPY')
              "
              @click="copyNewSecret"
            />
          </div>
          <div>
            <NextButton
              slate
              ghost
              sm
              type="button"
              :label="
                $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DONE')
              "
              @click="newSigningKey = null"
            />
          </div>
        </div>

        <ul
          v-if="signingKeys.length"
          class="flex flex-col mb-0 list-none ps-0 rounded-xl border border-n-weak divide-y divide-n-weak"
        >
          <li
            v-for="signingKey in signingKeys"
            :key="signingKey.id"
            class="flex gap-3 justify-between items-center px-3 py-2"
          >
            <div class="flex flex-col min-w-0">
              <span class="text-body-main text-n-slate-12">
                {{
                  $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.KEY_LABEL', {
                    suffix: signingKey.secret_suffix,
                  })
                }}
              </span>
              <span class="text-label-small text-n-slate-11">
                {{
                  $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.CREATED_AT', {
                    date: dateFormat(signingKey.created_at, KEY_DATE_FORMAT),
                  })
                }}
              </span>
            </div>
            <NextButton
              ruby
              ghost
              sm
              type="button"
              icon="i-lucide-trash-2"
              class="shrink-0"
              :label="
                $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.BUTTON')
              "
              @click="confirmDelete(signingKey)"
            />
          </li>
        </ul>
        <p
          v-else-if="!isFetching"
          class="mb-0 text-label-small text-n-slate-11"
        >
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.EMPTY') }}
        </p>

        <div>
          <NextButton
            slate
            outline
            sm
            type="button"
            icon="i-lucide-key-round"
            :label="$t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON')"
            :is-loading="isCreating"
            @click="createSigningKey"
          />
        </div>
      </div>

      <Dialog
        ref="deleteDialogRef"
        type="alert"
        :title="$t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.TITLE')"
        :description="
          $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.DESCRIPTION', {
            suffix: keyToDelete?.secret_suffix,
          })
        "
        :confirm-button-label="
          $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.CONFIRM')
        "
        :cancel-button-label="
          $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.CANCEL')
        "
        :is-loading="isDeleting"
        @confirm="deleteSigningKey"
      />
    </template>
  </component>
</template>
