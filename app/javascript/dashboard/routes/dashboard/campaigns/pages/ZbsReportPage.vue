<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import ZbsTemplatesAPI from 'dashboard/api/zbsTemplates';

import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const { t } = useI18n();
const inboxes = useMapGetter('inboxes/getInboxes');

const zaloOaInboxes = computed(() =>
  inboxes.value.filter(inbox => inbox.channel_type === INBOX_TYPES.ZALO_OA)
);
const inboxOptions = computed(() =>
  zaloOaInboxes.value.map(inbox => ({ value: inbox.id, label: inbox.name }))
);

const today = new Date();
const selectedInboxId = ref(zaloOaInboxes.value[0]?.id || '');
const month = ref(
  `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, '0')}`
);
const rows = ref([]);
const isLoading = ref(false);
const errorMessage = ref('');

const totals = computed(() =>
  rows.value.reduce(
    (sum, row) => ({
      total: sum.total + row.total,
      sent: sum.sent + row.sent,
      delivered: sum.delivered + row.delivered,
      failed: sum.failed + row.failed,
      estimated_cost: sum.estimated_cost + row.estimated_cost,
    }),
    { total: 0, sent: 0, delivered: 0, failed: 0, estimated_cost: 0 }
  )
);

const formatVnd = value => new Intl.NumberFormat('vi-VN').format(value);

const loadReport = async () => {
  if (!selectedInboxId.value || !month.value) return;
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await ZbsTemplatesAPI.getReport(
      selectedInboxId.value,
      month.value
    );
    rows.value = data.templates;
  } catch (error) {
    rows.value = [];
    errorMessage.value =
      error?.response?.data?.error || t('CAMPAIGN.ZBS.REPORT.LOAD_ERROR');
  } finally {
    isLoading.value = false;
  }
};

watch(zaloOaInboxes, value => {
  if (!selectedInboxId.value && value.length) {
    selectedInboxId.value = value[0].id;
  }
});
watch([selectedInboxId, month], loadReport, { immediate: true });
</script>

<template>
  <section class="flex flex-col w-full h-full overflow-hidden bg-n-surface-1">
    <header class="px-6">
      <div
        class="flex flex-wrap items-center justify-between w-full max-w-5xl gap-3 py-5 mx-auto"
      >
        <span class="text-heading-1 text-n-slate-12">
          {{ t('CAMPAIGN.ZBS.REPORT.HEADER_TITLE') }}
        </span>
        <div class="flex items-center gap-2">
          <Select
            v-if="inboxOptions.length > 1"
            v-model="selectedInboxId"
            :options="inboxOptions"
          />
          <Input v-model="month" type="month" size="sm" />
        </div>
      </div>
    </header>
    <main class="flex-1 px-6 overflow-y-auto">
      <div class="flex flex-col w-full max-w-5xl gap-3 py-4 mx-auto">
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CAMPAIGN.ZBS.REPORT.DESCRIPTION') }}
        </p>
        <div v-if="isLoading" class="flex justify-center py-10">
          <Spinner />
        </div>
        <p v-else-if="errorMessage" class="mb-0 text-sm text-n-ruby-11">
          {{ errorMessage }}
        </p>
        <p v-else-if="!rows.length" class="mb-0 text-sm text-n-slate-11">
          {{ t('CAMPAIGN.ZBS.REPORT.EMPTY') }}
        </p>
        <div v-else class="overflow-x-auto border rounded-xl border-n-weak">
          <table class="w-full text-sm text-n-slate-12">
            <thead class="text-xs text-n-slate-11 bg-n-alpha-1">
              <tr>
                <th class="px-4 py-2 font-medium text-start">
                  {{ t('CAMPAIGN.ZBS.REPORT.COLUMNS.TEMPLATE') }}
                </th>
                <th class="px-4 py-2 font-medium text-end">
                  {{ t('CAMPAIGN.ZBS.REPORT.COLUMNS.TOTAL') }}
                </th>
                <th class="px-4 py-2 font-medium text-end">
                  {{ t('CAMPAIGN.ZBS.REPORT.COLUMNS.SENT') }}
                </th>
                <th class="px-4 py-2 font-medium text-end">
                  {{ t('CAMPAIGN.ZBS.REPORT.COLUMNS.DELIVERED') }}
                </th>
                <th class="px-4 py-2 font-medium text-end">
                  {{ t('CAMPAIGN.ZBS.REPORT.COLUMNS.FAILED') }}
                </th>
                <th class="px-4 py-2 font-medium text-end">
                  {{ t('CAMPAIGN.ZBS.REPORT.COLUMNS.COST') }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="row in rows"
                :key="row.template_id"
                class="border-t border-n-weak"
              >
                <td class="px-4 py-2">{{ row.template_name }}</td>
                <td class="px-4 py-2 text-end">{{ row.total }}</td>
                <td class="px-4 py-2 text-end">{{ row.sent }}</td>
                <td class="px-4 py-2 text-end">{{ row.delivered }}</td>
                <td class="px-4 py-2 text-end">{{ row.failed }}</td>
                <td class="px-4 py-2 text-end">
                  {{ formatVnd(row.estimated_cost) }}
                </td>
              </tr>
              <tr class="font-medium border-t border-n-weak">
                <td class="px-4 py-2">
                  {{ t('CAMPAIGN.ZBS.REPORT.TOTAL_ROW') }}
                </td>
                <td class="px-4 py-2 text-end">{{ totals.total }}</td>
                <td class="px-4 py-2 text-end">{{ totals.sent }}</td>
                <td class="px-4 py-2 text-end">{{ totals.delivered }}</td>
                <td class="px-4 py-2 text-end">{{ totals.failed }}</td>
                <td class="px-4 py-2 text-end">
                  {{ formatVnd(totals.estimated_cost) }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </main>
  </section>
</template>
