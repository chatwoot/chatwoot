<script setup>
import { computed, onMounted, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ZaloGroupsAPI from 'dashboard/api/zaloGroups';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();

const groups = ref([]);
const packages = ref([]);
const isLoading = ref(false);
const errorMessage = ref('');
const showForm = ref(false);
const isCreating = ref(false);
const candidateQuery = ref('');
const candidates = ref([]);

const form = reactive({ name: '', description: '', assetId: '', members: [] });

const packageOptions = computed(() =>
  packages.value.map(item => ({
    value: item.asset_id,
    label: t('INBOX_MGMT.ZALO_GROUPS.PACKAGE', {
      type: item.product_type,
      date: item.valid_through || '',
    }),
  }))
);
const canCreate = computed(
  () => form.name.trim() && form.assetId && form.members.length
);

const responseError = (error, fallback) =>
  error?.response?.data?.error || fallback;

const loadGroups = async () => {
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZaloGroupsAPI.getAll(props.inbox.id);
    groups.value = data.groups;
  } catch (error) {
    errorMessage.value = responseError(
      error,
      t('INBOX_MGMT.ZALO_GROUPS.LOAD_ERROR')
    );
  } finally {
    isLoading.value = false;
  }
};

const openForm = async () => {
  showForm.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZaloGroupsAPI.quota(props.inbox.id);
    packages.value = data.packages;
  } catch (error) {
    errorMessage.value = responseError(
      error,
      t('INBOX_MGMT.ZALO_GROUPS.LOAD_ERROR')
    );
  }
};

const searchCandidates = async () => {
  const { data } = await ZaloGroupsAPI.candidates(
    props.inbox.id,
    candidateQuery.value
  );
  candidates.value = data.contacts;
};

const toggleMember = contact => {
  const index = form.members.findIndex(member => member.id === contact.id);
  if (index >= 0) form.members.splice(index, 1);
  else form.members.push(contact);
};
const isMember = contact =>
  form.members.some(member => member.id === contact.id);

const createGroup = async () => {
  isCreating.value = true;
  errorMessage.value = '';
  try {
    await ZaloGroupsAPI.create(props.inbox.id, {
      name: form.name,
      description: form.description,
      asset_id: form.assetId,
      member_contact_ids: form.members.map(member => member.id),
    });
    useAlert(t('INBOX_MGMT.ZALO_GROUPS.CREATED'));
    Object.assign(form, {
      name: '',
      description: '',
      assetId: '',
      members: [],
    });
    showForm.value = false;
    loadGroups();
  } catch (error) {
    errorMessage.value = responseError(
      error,
      t('INBOX_MGMT.ZALO_GROUPS.CREATE_ERROR')
    );
  } finally {
    isCreating.value = false;
  }
};

watch(candidateQuery, searchCandidates);
onMounted(() => {
  loadGroups();
  searchCandidates();
});
</script>

<template>
  <div class="flex flex-col gap-4 py-4">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <p class="mb-0 text-sm text-n-slate-11 max-w-2xl">
        {{ t('INBOX_MGMT.ZALO_GROUPS.DESCRIPTION') }}
      </p>
      <Button
        v-if="!showForm"
        :label="t('INBOX_MGMT.ZALO_GROUPS.NEW')"
        icon="i-lucide-plus"
        size="sm"
        @click="openForm"
      />
    </div>

    <p v-if="errorMessage" class="mb-0 text-sm text-n-ruby-11">
      {{ errorMessage }}
    </p>

    <div
      v-if="showForm"
      class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
    >
      <Input v-model="form.name" :label="t('INBOX_MGMT.ZALO_GROUPS.NAME')" />
      <Input
        v-model="form.description"
        :label="t('INBOX_MGMT.ZALO_GROUPS.GROUP_DESCRIPTION')"
      />
      <div class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('INBOX_MGMT.ZALO_GROUPS.PACKAGE_LABEL') }}
        </span>
        <p v-if="!packages.length" class="mb-0 text-sm text-n-slate-11">
          {{ t('INBOX_MGMT.ZALO_GROUPS.NO_PACKAGES') }}
        </p>
        <Select
          v-else
          v-model="form.assetId"
          :options="packageOptions"
          :placeholder="t('INBOX_MGMT.ZALO_GROUPS.PACKAGE_PLACEHOLDER')"
        />
      </div>
      <div class="flex flex-col gap-2">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('INBOX_MGMT.ZALO_GROUPS.MEMBERS') }}
        </span>
        <span class="text-xs text-n-slate-11">
          {{ t('INBOX_MGMT.ZALO_GROUPS.MEMBERS_HINT') }}
        </span>
        <Input
          v-model="candidateQuery"
          size="sm"
          :placeholder="t('INBOX_MGMT.ZALO_GROUPS.SEARCH')"
        />
        <div class="flex flex-wrap gap-2">
          <button
            v-for="contact in candidates"
            :key="contact.id"
            type="button"
            class="px-2 py-1 text-xs border rounded-lg"
            :class="
              isMember(contact)
                ? 'border-n-blue-9 bg-n-blue-3 text-n-blue-11'
                : 'border-n-weak text-n-slate-12'
            "
            @click="toggleMember(contact)"
          >
            {{ contact.name || contact.phone_number || contact.id }}
          </button>
        </div>
        <span v-if="form.members.length" class="text-xs text-n-slate-11">
          {{
            t('INBOX_MGMT.ZALO_GROUPS.SELECTED', {
              count: form.members.length,
            })
          }}
        </span>
      </div>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('INBOX_MGMT.ZALO_GROUPS.CANCEL')"
          size="sm"
          slate
          faded
          @click="showForm = false"
        />
        <Button
          :label="t('INBOX_MGMT.ZALO_GROUPS.CREATE')"
          size="sm"
          :is-loading="isCreating"
          :disabled="!canCreate"
          @click="createGroup"
        />
      </div>
    </div>

    <div v-if="isLoading" class="flex justify-center py-6">
      <Spinner />
    </div>
    <p v-else-if="!groups.length" class="mb-0 text-sm text-n-slate-11">
      {{ t('INBOX_MGMT.ZALO_GROUPS.EMPTY') }}
    </p>
    <template v-else>
      <div
        v-for="group in groups"
        :key="group.group_id"
        class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 border rounded-xl border-n-weak"
      >
        <div class="flex flex-col gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ group.name }}
          </span>
          <div class="flex gap-3 text-xs text-n-slate-11">
            <span>
              {{
                t('INBOX_MGMT.ZALO_GROUPS.MEMBER_COUNT', {
                  count: group.total_member,
                })
              }}
            </span>
            <span>
              {{
                group.status === 'enabled'
                  ? t('INBOX_MGMT.ZALO_GROUPS.ENABLED')
                  : t('INBOX_MGMT.ZALO_GROUPS.DISABLED')
              }}
            </span>
          </div>
        </div>
        <a
          v-if="group.group_link"
          :href="group.group_link"
          target="_blank"
          rel="noopener noreferrer"
          class="text-sm text-n-blue-11 hover:underline"
        >
          {{ group.group_link }}
        </a>
      </div>
    </template>
  </div>
</template>
