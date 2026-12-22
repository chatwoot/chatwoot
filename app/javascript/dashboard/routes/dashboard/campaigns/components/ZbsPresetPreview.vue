<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { ZALO_BANK_BINS } from 'dashboard/helper/zaloBankBins';

// How a ready-made ZBS template looks in a Zalo chat. Parameters show their sample values, highlighted
// because they change per customer; the unit's own logo, image, bank account and voucher show when
// given, otherwise placeholders stand in for them.
const props = defineProps({
  preset: { type: Object, required: true },
  header: { type: Object, default: () => ({}) },
  payment: { type: Object, default: () => ({}) },
  voucher: { type: Object, default: () => ({}) },
});

const { t } = useI18n();

const PARAM_PATTERN = /(<[a-zA-Z0-9_]+>)/;
// Zalo draws template buttons in its own blue, which the miConnect palette does not have.
// The 16:9 placeholder takes the colour of the template's tag: transaction, customer care, promotion.
const IMAGE_CLASSES = {
  1: 'bg-n-violet-9',
  2: 'bg-n-teal-9',
  3: 'bg-n-ruby-9',
};

const headerType = computed(
  () => props.header.type || props.preset.header_types[0]
);
const bankName = computed(
  () => ZALO_BANK_BINS.find(bank => bank.bin === props.payment.bank_code)?.name
);

// Splits a text into plain parts and parameters, each parameter replaced by its sample value.
const parts = text =>
  (text || '')
    .split(PARAM_PATTERN)
    .filter(Boolean)
    .map(part => {
      const name = part.match(/^<([a-zA-Z0-9_]+)>$/)?.[1];
      if (!name) return { text: part, param: false };
      const sample = props.preset.params.find(
        param => param.name === name
      )?.sample_value;
      return { text: sample || part, param: true };
    });
</script>

<template>
  <div class="flex flex-col gap-2 p-3 rounded-xl bg-n-slate-3">
    <div class="flex items-center gap-1.5 text-xs text-n-slate-10">
      <span class="size-5 rounded-full bg-n-slate-6" />
      {{ t('ZBS_DESIGNER.PREVIEW.OA_NAME') }}
    </div>
    <div
      class="flex flex-col gap-2 p-3 text-sm leading-relaxed shadow-sm rounded-xl bg-n-solid-1 text-n-slate-12"
    >
      <template v-if="headerType === 'image'">
        <img
          v-if="header.image?.preview"
          :src="header.image.preview"
          :alt="t('ZBS_DESIGNER.EDITOR.IMAGE_SLOT')"
          class="w-full rounded-lg"
        />
        <div
          v-else
          class="flex items-center justify-center w-full text-xs font-medium text-white rounded-lg aspect-video"
          :class="IMAGE_CLASSES[preset.tag]"
        >
          {{ t('ZBS_DESIGNER.PREVIEW.IMAGE') }}
        </div>
      </template>
      <template v-else>
        <img
          v-if="header.light?.preview"
          :src="header.light.preview"
          :alt="t('ZBS_DESIGNER.EDITOR.LOGO_LIGHT')"
          class="self-start object-contain h-6"
        />
        <span
          v-else
          class="self-start px-2.5 py-0.5 text-xs border border-dashed rounded-md border-n-strong text-n-slate-10"
        >
          {{ t('ZBS_DESIGNER.PREVIEW.LOGO') }}
        </span>
      </template>

      <p class="mb-0 font-semibold">
        <span
          v-for="(part, index) in parts(preset.title)"
          :key="index"
          :class="{ 'px-0.5 rounded bg-n-amber-3 text-n-amber-11': part.param }"
        >
          {{ part.text }}
        </span>
      </p>
      <template v-for="(block, index) in preset.blocks" :key="index">
        <p v-if="block.type === 'paragraph'" class="mb-0 text-n-slate-11">
          <span
            v-for="(part, partIndex) in parts(block.text)"
            :key="partIndex"
            :class="{
              'px-0.5 rounded bg-n-amber-3 text-n-amber-11': part.param,
            }"
          >
            {{ part.text }}
          </span>
        </p>
        <div
          v-else
          class="grid grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-1.5 pt-2 text-xs border-t border-n-weak"
        >
          <template v-for="(row, rowIndex) in block.rows" :key="rowIndex">
            <span class="whitespace-nowrap text-n-slate-11">
              {{ row.title }}
            </span>
            <span class="text-end">
              <span
                v-for="(part, partIndex) in parts(row.value)"
                :key="partIndex"
                :class="{
                  'px-0.5 rounded bg-n-amber-3 text-n-amber-11': part.param,
                }"
              >
                {{ part.text }}
              </span>
            </span>
          </template>
        </div>
      </template>

      <template v-if="preset.template_type === 3">
        <div
          class="flex flex-col gap-0.5 p-2.5 text-xs border rounded-lg border-n-weak bg-n-alpha-1"
        >
          <span class="text-n-slate-11">
            {{ bankName || t('ZBS_DESIGNER.PREVIEW.BANK') }}
          </span>
          <span>
            {{ payment.account_name || t('ZBS_DESIGNER.PREVIEW.ACCOUNT_NAME') }}
          </span>
          <span>
            {{
              payment.bank_account || t('ZBS_DESIGNER.PREVIEW.ACCOUNT_NUMBER')
            }}
          </span>
          <span class="text-base font-bold">
            <span
              v-for="(part, index) in parts(preset.payment.amount)"
              :key="index"
              :class="{
                'px-0.5 rounded bg-n-amber-3 text-n-amber-11': part.param,
              }"
            >
              {{ part.text }}
            </span>
            {{ t('ZBS_DESIGNER.PREVIEW.CURRENCY') }}
          </span>
        </div>
        <span
          class="py-2 text-xs font-semibold text-center rounded-lg bg-n-alpha-2 text-n-slate-12"
        >
          {{ t('ZBS_DESIGNER.PAYMENT.FIXED_BUTTON') }}
        </span>
      </template>
      <template v-else-if="preset.template_type === 4">
        <div
          class="flex flex-col gap-1 p-2.5 border border-dashed rounded-lg border-n-ruby-8 bg-n-ruby-2"
        >
          <span class="font-semibold text-n-ruby-11">
            {{ voucher.name || t('ZBS_DESIGNER.PREVIEW.VOUCHER_NAME') }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{
              voucher.condition || t('ZBS_DESIGNER.PREVIEW.VOUCHER_CONDITION')
            }}
          </span>
          <span
            class="self-start px-2 py-0.5 text-xs font-bold tracking-wider border rounded-md border-n-ruby-6 bg-n-solid-1 text-n-ruby-11"
          >
            {{ parts(preset.voucher.voucher_code)[0].text }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ parts(preset.voucher.end_date)[0].text }}
          </span>
        </div>
        <span
          class="py-2 text-xs font-semibold text-center rounded-lg bg-n-alpha-2 text-n-slate-12"
        >
          {{ t('ZBS_DESIGNER.VOUCHER.FIXED_BUTTON') }}
        </span>
      </template>
      <div
        v-else-if="preset.template_type === 5"
        class="flex justify-center gap-2 py-1 text-xl text-n-amber-9"
      >
        <span
          v-for="item in preset.rating.items"
          :key="item.rate"
          class="i-lucide-star"
        />
      </div>

      <span
        v-for="(button, index) in preset.buttons"
        :key="index"
        class="py-2 text-xs font-semibold text-center rounded-lg"
        :class="
          index === 0
            ? 'bg-[#0068FF] text-white'
            : 'bg-[#E8F0FF] text-[#0068FF]'
        "
      >
        {{ button.title }}
      </span>
    </div>
  </div>
</template>
