<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { VISIBILITY } from 'dashboard/helper/cannedResponseHelper';

import Icon from 'dashboard/components-next/icon/Icon.vue';

const visibility = defineModel({ type: String, required: true });

const { t } = useI18n();

const options = computed(() => [
  {
    value: VISIBILITY.PERSONAL,
    label: t('CANNED_MGMT.VISIBILITY.PERSONAL.LABEL'),
    description: t('CANNED_MGMT.VISIBILITY.PERSONAL.DESCRIPTION'),
  },
  {
    value: VISIBILITY.SHARED,
    label: t('CANNED_MGMT.VISIBILITY.SHARED.LABEL'),
    description: t('CANNED_MGMT.VISIBILITY.SHARED.DESCRIPTION'),
  },
]);
</script>

<template>
  <div class="flex flex-col gap-1">
    <span
      id="canned-response-visibility-label"
      class="mb-0.5 text-heading-3 text-n-slate-12"
    >
      {{ t('CANNED_MGMT.VISIBILITY.LABEL') }}
    </span>
    <div
      role="radiogroup"
      aria-labelledby="canned-response-visibility-label"
      class="grid grid-cols-2 gap-2"
    >
      <label
        v-for="option in options"
        :key="option.value"
        class="relative cursor-pointer"
      >
        <input
          v-model="visibility"
          type="radio"
          name="canned-response-visibility"
          :value="option.value"
          class="peer sr-only"
        />
        <span
          class="flex flex-col h-full gap-1 px-3 py-2.5 rounded-lg outline outline-1 -outline-offset-1 outline-n-strong peer-checked:outline-n-brand peer-checked:bg-n-blue-2 peer-focus-visible:ring-2 peer-focus-visible:ring-n-brand"
        >
          <span class="flex items-center justify-between gap-2">
            <span
              class="text-n-slate-12"
              :class="
                visibility === option.value
                  ? 'text-heading-3'
                  : 'text-body-main'
              "
            >
              {{ option.label }}
            </span>
            <Icon
              v-if="visibility === option.value"
              icon="i-lucide-check"
              class="flex-shrink-0 size-4 text-n-blue-11"
            />
          </span>
          <span class="text-label-small text-n-slate-11">
            {{ option.description }}
          </span>
        </span>
      </label>
    </div>
  </div>
</template>
