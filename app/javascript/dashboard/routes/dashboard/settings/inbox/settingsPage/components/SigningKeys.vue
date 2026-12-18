<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useBranding } from 'shared/composables/useBranding';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { dateFormat } from 'shared/helpers/timeHelper';
import InboxesAPI from 'dashboard/api/inboxes';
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
const KEY_SUFFIX_CLASS =
  'px-1 py-0.5 font-mono rounded bg-n-alpha-2 text-n-slate-12';

const { t } = useI18n();
const { replaceInstallationName } = useBranding();
// The page reuses this component across inboxes, so a newer list request cancels an older one
const { run: runFetchRequest, isPending: isFetching } = useAbortableRequest();

const signingKeys = ref([]);
// The server owns the limit and sends it with the list
const maxKeys = ref(null);
const isCreating = ref(false);
const isDeleting = ref(false);
// The server returns a key's full secret only when it creates the key
const newSigningKey = ref(null);
const keyToDelete = ref(null);
const deleteDialogRef = ref(null);

const fetchSigningKeys = async () => {
  try {
    const response = await runFetchRequest(signal =>
      InboxesAPI.getSigningKeys(props.inbox.id, { signal })
    );
    // A newer request replaced this one
    if (!response) return;

    signingKeys.value = response.data.payload;
    maxKeys.value = response.data.meta.max_keys;
  } catch (error) {
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.FETCH_ERROR'));
  }
};

const createSigningKey = async () => {
  // A second create would replace the first key's secret before the admin copies it
  if (isCreating.value || newSigningKey.value) return;

  const inboxId = props.inbox.id;
  isCreating.value = true;
  try {
    const { data } = await InboxesAPI.createSigningKey(inboxId);
    // The admin opened another inbox while the key was being created
    if (props.inbox.id !== inboxId) return;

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

const isAtKeyLimit = computed(
  () => maxKeys.value !== null && signingKeys.value.length >= maxKeys.value
);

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
  // The admin can open the dialog for another key while this request runs
  const deletedKey = keyToDelete.value;
  isDeleting.value = true;
  try {
    await InboxesAPI.deleteSigningKey(props.inbox.id, deletedKey.id);
    // A deleted key no longer signs anything, so its secret is not worth copying
    if (newSigningKey.value?.id === deletedKey.id) {
      newSigningKey.value = null;
    }
    if (keyToDelete.value.id === deletedKey.id) {
      deleteDialogRef.value.close();
    }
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
    maxKeys.value = null;
    fetchSigningKeys();
  },
  { immediate: true }
);
</script>

<template>
  <div class="flex flex-col gap-3 w-full">
    <div
      v-if="newSigningKey"
      class="flex flex-col gap-2 p-3 rounded-xl border border-n-amber-4 bg-n-amber-3"
    >
      <p class="mb-0 text-body-main text-n-slate-12">
        {{ $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.TITLE') }}
      </p>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{
          replaceInstallationName(
            $t(
              'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DESCRIPTION'
            )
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
          <I18nT
            keypath="INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.KEY_LABEL"
            tag="span"
            scope="global"
            class="text-body-main text-n-slate-12"
          >
            <template #suffix>
              <code :class="KEY_SUFFIX_CLASS">
                {{ signingKey.secret_suffix }}
              </code>
            </template>
          </I18nT>
          <span class="text-body-main text-n-slate-11">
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
          :label="$t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.BUTTON')"
          @click="confirmDelete(signingKey)"
        />
      </li>
    </ul>
    <div
      v-else-if="!isFetching"
      class="flex flex-col gap-3 items-center px-6 py-8 text-center rounded-xl border border-dashed border-n-weak"
    >
      <span
        class="grid place-content-center rounded-full size-10 bg-n-alpha-2 text-n-slate-11"
      >
        <span class="i-lucide-key-round size-5" />
      </span>
      <div class="flex flex-col gap-1 max-w-md">
        <p class="mb-0 text-heading-3 text-n-slate-12">
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.EMPTY.TITLE') }}
        </p>
        <p class="mb-0 text-body-main text-n-slate-11">
          {{
            $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.EMPTY.DESCRIPTION')
          }}
        </p>
      </div>
      <NextButton
        sm
        type="button"
        icon="i-lucide-key-round"
        :label="$t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON')"
        :is-loading="isCreating"
        :disabled="isCreating"
        @click="createSigningKey"
      />
    </div>

    <template v-if="signingKeys.length">
      <p class="mb-0 text-body-main text-n-slate-11">
        {{
          isAtKeyLimit
            ? $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ROTATE.AT_LIMIT', {
                limit: maxKeys,
              })
            : $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ROTATE.HINT')
        }}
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
          :disabled="isAtKeyLimit || isCreating || !!newSigningKey"
          @click="createSigningKey"
        />
      </div>
    </template>
    <Dialog
      ref="deleteDialogRef"
      type="alert"
      :title="$t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.TITLE')"
      :confirm-button-label="
        $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.CONFIRM')
      "
      :cancel-button-label="
        $t('INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.CANCEL')
      "
      :is-loading="isDeleting"
      @confirm="deleteSigningKey"
    >
      <template #description>
        <I18nT
          keypath="INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.DESCRIPTION"
          tag="p"
          scope="global"
          class="mb-0 text-body-main text-n-slate-11"
        >
          <template #suffix>
            <code :class="KEY_SUFFIX_CLASS">
              {{ keyToDelete?.secret_suffix }}
            </code>
          </template>
        </I18nT>
      </template>
    </Dialog>
  </div>
</template>
