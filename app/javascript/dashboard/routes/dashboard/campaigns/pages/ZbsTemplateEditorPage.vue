<script setup>
import { computed, reactive, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import ZbsTemplateDesignsAPI from 'dashboard/api/zbsTemplateDesigns';
import { ZALO_BANK_BINS } from 'dashboard/helper/zaloBankBins';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import ZbsPresetPreview from '../components/ZbsPresetPreview.vue';

// The template text comes from a Tekomi preset; a unit only adds its logo or image, where the buttons
// lead, and the bank account or voucher of payment and voucher presets.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const inboxId = Number(route.params.inboxId);
const designId = ref(
  route.params.designId ? Number(route.params.designId) : null
);

// Zalo's image limit for ZBS templates.
const MAX_IMAGE_BYTES = 500 * 1024;

const preset = ref(null);
const state = reactive({
  status: 'draft',
  rejectionReason: '',
  header: { type: 'logo', light: null, dark: null, image: null },
  buttonContents: [],
  payment: { bank_code: '', account_name: '', bank_account: '' },
  voucher: { name: '', condition: '' },
});
const isSaving = ref(false);
const uploadingSlot = ref('');
const errorMessage = ref('');
const showProblems = ref(false);

const isEditable = computed(() => ['draft', 'rejected'].includes(state.status));
const presetName = computed(() =>
  preset.value
    ? t(`ZBS_DESIGNER.PRESETS.${preset.value.key.toUpperCase()}.NAME`)
    : ''
);
const bankOptions = ZALO_BANK_BINS.map(bank => ({
  value: bank.bin,
  label: `${bank.name} (${bank.bin})`,
}));
const imageSlots = computed(() =>
  state.header.type === 'image'
    ? [{ key: 'image', label: t('ZBS_DESIGNER.EDITOR.IMAGE_SLOT') }]
    : [
        { key: 'light', label: t('ZBS_DESIGNER.EDITOR.LOGO_LIGHT') },
        { key: 'dark', label: t('ZBS_DESIGNER.EDITOR.LOGO_DARK') },
      ]
);
const buttonLabel = button =>
  `${button.title} · ${
    button.type === 2
      ? t('ZBS_DESIGNER.BUTTON_TYPES.PHONE')
      : t('ZBS_DESIGNER.BUTTON_TYPES.WEBSITE')
  }`;
const buttonPlaceholder = button =>
  button.type === 2
    ? t('ZBS_DESIGNER.EDITOR.BUTTON_PHONE')
    : t('ZBS_DESIGNER.EDITOR.BUTTON_URL');

const lengthOutside = (text, min, max) => {
  const length = (text || '').trim().length;
  return length < min || length > max;
};

// Zalo rejects a submission that breaks these rules, so they are checked before submitting.
const problems = computed(() => {
  if (!preset.value) return [];
  const list = [];
  const { header, payment, voucher } = state;
  if (
    header.type === 'logo'
      ? !header.light?.media_id || !header.dark?.media_id
      : !header.image?.media_id
  )
    list.push(t('ZBS_DESIGNER.RULES.HEADER'));
  if (
    preset.value.buttons.some(
      (_, index) => !(state.buttonContents[index] || '').trim()
    )
  )
    list.push(t('ZBS_DESIGNER.RULES.BUTTON'));
  if (
    preset.value.template_type === 3 &&
    (!payment.bank_code ||
      lengthOutside(payment.account_name, 1, 100) ||
      lengthOutside(payment.bank_account, 1, 100))
  )
    list.push(t('ZBS_DESIGNER.RULES.PAYMENT'));
  if (
    preset.value.template_type === 4 &&
    (lengthOutside(voucher.name, 1, 30) ||
      lengthOutside(voucher.condition, 1, 40))
  )
    list.push(t('ZBS_DESIGNER.RULES.VOUCHER'));
  return list;
});

const readAsDataUrl = file =>
  new Promise(resolve => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.readAsDataURL(file);
  });

const imageSize = src =>
  new Promise(resolve => {
    const image = new Image();
    image.onload = () =>
      resolve({ width: image.naturalWidth, height: image.naturalHeight });
    image.src = src;
  });

// Zalo wants a 400x96 PNG logo, or a 16:9 JPG/PNG image, each at most 500 KB.
const uploadImage = async (slot, event) => {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file) return;
  errorMessage.value = '';
  const isLogo = slot !== 'image';
  if (file.size > MAX_IMAGE_BYTES) {
    errorMessage.value = t('ZBS_DESIGNER.RULES.IMAGE_SIZE');
    return;
  }
  const dataUrl = await readAsDataUrl(file);
  const { width, height } = await imageSize(dataUrl);
  const validShape = isLogo
    ? file.type === 'image/png' && width === 400 && height === 96
    : Math.abs(width / height - 16 / 9) < 0.02;
  if (!validShape) {
    errorMessage.value = isLogo
      ? t('ZBS_DESIGNER.RULES.LOGO_SHAPE')
      : t('ZBS_DESIGNER.RULES.IMAGE_SHAPE');
    return;
  }
  uploadingSlot.value = slot;
  try {
    const { data } = await ZbsTemplateDesignsAPI.uploadImage(inboxId, file);
    state.header[slot] = { media_id: data.media_id, preview: dataUrl };
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.error || t('ZBS_DESIGNER.EDITOR.UPLOAD_ERROR');
  } finally {
    uploadingSlot.value = '';
  }
};

const payload = () => ({
  preset: preset.value.key,
  header: state.header,
  button_contents: state.buttonContents,
  payment: state.payment,
  voucher: state.voucher,
});

const responseError = error =>
  error?.response?.data?.error ||
  error?.response?.data?.message ||
  t('ZBS_DESIGNER.EDITOR.SAVE_ERROR');

const save = async () => {
  const { data } = designId.value
    ? await ZbsTemplateDesignsAPI.update(inboxId, designId.value, payload())
    : await ZbsTemplateDesignsAPI.create(inboxId, payload());
  if (!designId.value) {
    router.replace({
      name: 'campaigns_zbs_template_edit',
      params: { inboxId, designId: data.id },
    });
  }
  designId.value = data.id;
};

const saveDraft = async () => {
  isSaving.value = true;
  errorMessage.value = '';
  try {
    await save();
    useAlert(t('ZBS_DESIGNER.EDITOR.SAVED'));
  } catch (error) {
    errorMessage.value = responseError(error);
  } finally {
    isSaving.value = false;
  }
};

const submit = async () => {
  showProblems.value = true;
  if (problems.value.length) return;
  isSaving.value = true;
  errorMessage.value = '';
  try {
    await save();
    await ZbsTemplateDesignsAPI.submit(inboxId, designId.value);
    useAlert(t('ZBS_DESIGNER.EDITOR.SUBMITTED'));
    router.push({ name: 'campaigns_zbs_templates' });
  } catch (error) {
    errorMessage.value = responseError(error);
  } finally {
    isSaving.value = false;
  }
};

onMounted(async () => {
  const { data: presets } = await ZbsTemplateDesignsAPI.presets(inboxId);
  if (!designId.value) {
    preset.value = presets.find(item => item.key === route.query.preset);
    [state.header.type] = preset.value.header_types;
    return;
  }
  const { data } = await ZbsTemplateDesignsAPI.show(inboxId, designId.value);
  const { layout } = data;
  preset.value = presets.find(item => item.key === layout.preset);
  Object.assign(state, {
    status: data.status,
    rejectionReason: data.rejection_reason || '',
    header: { ...state.header, ...layout.header },
    buttonContents: (layout.buttons || []).map(button => button.content),
    payment: { ...state.payment, ...layout.payment },
    voucher: { ...state.voucher, ...layout.voucher },
  });
});
</script>

<template>
  <section class="flex flex-col w-full h-full overflow-hidden bg-n-surface-1">
    <header class="px-6">
      <div
        class="flex flex-wrap items-center justify-between w-full max-w-6xl gap-3 py-5 mx-auto"
      >
        <span class="text-heading-1 text-n-slate-12">{{ presetName }}</span>
        <div v-if="isEditable && preset" class="flex items-center gap-2">
          <Button
            :label="t('ZBS_DESIGNER.EDITOR.SAVE_DRAFT')"
            size="sm"
            slate
            faded
            :is-loading="isSaving"
            @click="saveDraft"
          />
          <Button
            :label="t('ZBS_DESIGNER.EDITOR.SUBMIT')"
            size="sm"
            :is-loading="isSaving"
            @click="submit"
          />
        </div>
      </div>
    </header>
    <main v-if="preset" class="flex-1 px-6 overflow-y-auto">
      <div
        class="grid w-full max-w-6xl grid-cols-1 gap-6 py-4 mx-auto lg:grid-cols-[minmax(0,1fr)_20rem]"
      >
        <fieldset :disabled="!isEditable" class="flex flex-col min-w-0 gap-4">
          <p
            v-if="state.status === 'rejected' && state.rejectionReason"
            class="mb-0 text-sm text-n-ruby-11"
          >
            {{
              t('ZBS_DESIGNER.LIST.REJECTED_REASON', {
                reason: state.rejectionReason,
              })
            }}
          </p>
          <p v-if="errorMessage" class="mb-0 text-sm text-n-ruby-11">
            {{ errorMessage }}
          </p>
          <ul
            v-if="showProblems && problems.length"
            class="flex flex-col gap-1 p-3 mb-0 text-sm list-disc list-inside rounded-xl bg-n-ruby-2 text-n-ruby-11"
          >
            <li v-for="problem in problems" :key="problem">{{ problem }}</li>
          </ul>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('ZBS_DESIGNER.EDITOR.HINT') }}
          </p>

          <div class="flex flex-col gap-2">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('ZBS_DESIGNER.EDITOR.HEADER') }}
            </span>
            <div v-if="preset.header_types.length > 1" class="flex gap-2">
              <Button
                v-for="type in preset.header_types"
                :key="type"
                :label="
                  type === 'image'
                    ? t('ZBS_DESIGNER.EDITOR.HEADER_IMAGE')
                    : t('ZBS_DESIGNER.EDITOR.HEADER_LOGO')
                "
                size="xs"
                :slate="state.header.type !== type"
                :faded="state.header.type !== type"
                @click="state.header.type = type"
              />
            </div>
            <div class="flex flex-wrap gap-3">
              <label
                v-for="slot in imageSlots"
                :key="slot.key"
                class="flex flex-col items-center justify-center w-48 gap-1 p-2 text-xs border border-dashed cursor-pointer h-28 rounded-xl border-n-strong text-n-slate-11"
              >
                <img
                  v-if="state.header[slot.key]?.preview"
                  :src="state.header[slot.key].preview"
                  :alt="slot.label"
                  class="object-contain max-h-16"
                />
                <span>{{ slot.label }}</span>
                <span v-if="uploadingSlot === slot.key">
                  {{ t('ZBS_DESIGNER.EDITOR.UPLOADING') }}
                </span>
                <input
                  type="file"
                  accept="image/png,image/jpeg"
                  class="hidden"
                  @change="uploadImage(slot.key, $event)"
                />
              </label>
            </div>
          </div>

          <div v-if="preset.buttons.length" class="flex flex-col gap-3">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('ZBS_DESIGNER.EDITOR.BUTTONS') }}
            </span>
            <Input
              v-for="(button, index) in preset.buttons"
              :key="index"
              v-model="state.buttonContents[index]"
              :label="buttonLabel(button)"
              :placeholder="buttonPlaceholder(button)"
            />
          </div>

          <div v-if="preset.template_type === 3" class="flex flex-col gap-3">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('ZBS_DESIGNER.PAYMENT.TITLE') }}
            </span>
            <p class="mb-0 text-xs text-n-slate-11">
              {{ t('ZBS_DESIGNER.PAYMENT.HINT') }}
            </p>
            <div class="flex flex-col gap-1">
              <span class="text-sm text-n-slate-12">
                {{ t('ZBS_DESIGNER.PAYMENT.BANK') }}
              </span>
              <Select
                v-model="state.payment.bank_code"
                :options="bankOptions"
                :placeholder="t('ZBS_DESIGNER.PAYMENT.BANK_PLACEHOLDER')"
              />
            </div>
            <Input
              v-model="state.payment.account_name"
              :label="t('ZBS_DESIGNER.PAYMENT.ACCOUNT_NAME')"
            />
            <Input
              v-model="state.payment.bank_account"
              :label="t('ZBS_DESIGNER.PAYMENT.ACCOUNT_NUMBER')"
            />
          </div>

          <div v-if="preset.template_type === 4" class="flex flex-col gap-3">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('ZBS_DESIGNER.VOUCHER.TITLE') }}
            </span>
            <p class="mb-0 text-xs text-n-slate-11">
              {{ t('ZBS_DESIGNER.VOUCHER.HINT') }}
            </p>
            <Input
              v-model="state.voucher.name"
              :label="t('ZBS_DESIGNER.VOUCHER.NAME')"
            />
            <Input
              v-model="state.voucher.condition"
              :label="t('ZBS_DESIGNER.VOUCHER.CONDITION')"
            />
          </div>

          <div class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('ZBS_DESIGNER.EDITOR.PARAMS') }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ t('ZBS_DESIGNER.EDITOR.PARAMS_HINT') }}
            </span>
            <div class="flex flex-wrap gap-2">
              <code
                v-for="param in preset.params"
                :key="param.name"
                class="px-2 py-0.5 text-xs rounded-md bg-n-alpha-2 text-n-slate-12"
              >
                {{ `<${param.name}>` }}
              </code>
            </div>
          </div>
        </fieldset>

        <aside class="flex justify-center lg:sticky lg:top-0 lg:self-start">
          <div
            class="w-full max-w-xs p-3 border rounded-3xl border-n-strong bg-n-alpha-1"
          >
            <p class="mb-2 text-xs text-center text-n-slate-11">
              {{ t('ZBS_DESIGNER.EDITOR.PREVIEW') }}
            </p>
            <ZbsPresetPreview
              :preset="preset"
              :header="state.header"
              :payment="state.payment"
              :voucher="state.voucher"
            />
          </div>
        </aside>
      </div>
    </main>
  </section>
</template>
