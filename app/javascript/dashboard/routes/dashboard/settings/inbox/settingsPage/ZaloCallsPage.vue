<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import ZaloCallsAPI from 'dashboard/api/zaloCalls';

import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const CALL_TYPES = ['audio', 'video', 'audio_and_video'];

const { t } = useI18n();

const branches = ref([]);
const branchId = ref('');
const callType = ref(CALL_TYPES[0]);
const link = ref(null);
const isLoading = ref(false);
const isCreating = ref(false);
const errorMessage = ref('');

const branchOptions = computed(() => [
  { value: '', label: t('ZALO_CALLS.LINKS.ANY_BRANCH') },
  ...branches.value.map(branch => ({
    value: String(branch.branch_id),
    label:
      branch.status === 'on'
        ? branch.branch_name
        : t('ZALO_CALLS.LINKS.BRANCH_OFF', { name: branch.branch_name }),
  })),
]);
const callTypeOptions = CALL_TYPES.map(type => ({
  value: type,
  label: t(`ZALO_CALLS.CONSENT.CALL_TYPES.${type.toUpperCase()}`),
}));
const expiresAtLabel = computed(() =>
  link.value
    ? t('ZALO_CALLS.LINKS.EXPIRES_AT', {
        time: new Date(link.value.expires_at).toLocaleString(),
      })
    : ''
);

const responseError = (error, fallback) =>
  error?.response?.data?.error || fallback;

const loadBranches = async () => {
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZaloCallsAPI.getCallCenter(props.inbox.id);
    branches.value = data.branches;
  } catch (error) {
    errorMessage.value = responseError(error, t('ZALO_CALLS.LINKS.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const createLink = async () => {
  isCreating.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZaloCallsAPI.createInboundLink(props.inbox.id, {
      callType: callType.value,
      branchId: branchId.value,
    });
    link.value = data;
  } catch (error) {
    errorMessage.value = responseError(
      error,
      t('ZALO_CALLS.LINKS.CREATE_ERROR')
    );
  } finally {
    isCreating.value = false;
  }
};

const copyLink = async () => {
  await copyTextToClipboard(link.value.call_link);
  useAlert(t('ZALO_CALLS.LINKS.COPIED'));
};

onMounted(loadBranches);
</script>

<template>
  <div class="flex flex-col gap-4 py-4">
    <p class="mb-0 text-sm text-n-slate-11 max-w-2xl">
      {{ t('ZALO_CALLS.LINKS.DESCRIPTION') }}
    </p>

    <div v-if="isLoading" class="flex justify-center py-6">
      <Spinner />
    </div>

    <template v-else>
      <p
        v-if="!branches.length && !errorMessage"
        class="mb-0 text-sm text-n-amber-11"
      >
        {{ t('ZALO_CALLS.LINKS.NO_BRANCHES') }}
      </p>

      <div class="grid gap-4 sm:grid-cols-2">
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium text-n-slate-12">
            {{ t('ZALO_CALLS.LINKS.BRANCH_LABEL') }}
          </label>
          <Select v-model="branchId" :options="branchOptions" />
        </div>
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium text-n-slate-12">
            {{ t('ZALO_CALLS.CONSENT.CALL_TYPE_LABEL') }}
          </label>
          <Select v-model="callType" :options="callTypeOptions" />
        </div>
      </div>

      <div>
        <Button
          :label="t('ZALO_CALLS.LINKS.CREATE')"
          icon="i-ph-phone-call"
          type="button"
          :is-loading="isCreating"
          @click="createLink"
        />
      </div>
    </template>

    <p v-if="errorMessage" class="mb-0 text-sm text-n-ruby-11">
      {{ errorMessage }}
    </p>

    <div
      v-if="link"
      class="flex flex-col gap-4 p-4 border rounded-xl border-n-weak sm:flex-row"
    >
      <a
        v-tooltip.top="t('ZALO_CALLS.LINKS.OPEN_QR')"
        :href="link.qr_code"
        target="_blank"
        rel="noopener noreferrer"
        class="shrink-0"
      >
        <img
          :src="link.qr_code"
          :alt="t('ZALO_CALLS.LINKS.QR_ALT')"
          class="object-contain bg-white rounded-lg size-40"
        />
      </a>
      <div class="flex flex-col min-w-0 gap-3">
        <a
          :href="link.call_link"
          target="_blank"
          rel="noopener noreferrer"
          class="text-sm break-all text-n-blue-11 hover:underline"
        >
          {{ link.call_link }}
        </a>
        <span class="text-xs text-n-slate-11">{{ expiresAtLabel }}</span>
        <div>
          <Button
            :label="t('ZALO_CALLS.LINKS.COPY')"
            icon="i-lucide-copy"
            size="sm"
            slate
            faded
            type="button"
            @click="copyLink"
          />
        </div>
      </div>
    </div>
  </div>
</template>
