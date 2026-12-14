<script setup>
import { useI18n } from 'vue-i18n';
import { isFooterLinkUrlValid } from 'dashboard/helper/portalHelper';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';

const footerText = defineModel('text', { type: String, default: '' });
const columns = defineModel('columns', { type: Array, default: () => [] });

const { t } = useI18n();

const FOOTER_COLUMN_LIMIT = 4;
const FOOTER_LINK_LIMIT = 8;

const addColumn = () => columns.value.push({ name: '', links: [] });
const removeColumn = index => columns.value.splice(index, 1);
const addLink = column => column.links.push({ label: '', url: '' });
const removeLink = (column, index) => column.links.splice(index, 1);

const labelError = ({ label, url }) =>
  !label.trim() && url.trim()
    ? t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.LINKS.LABEL_ERROR')
    : '';

const urlError = ({ label, url }) =>
  (label.trim() || url.trim()) && !isFooterLinkUrlValid(url.trim())
    ? t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.LINKS.URL_ERROR')
    : '';
</script>

<template>
  <section class="flex flex-col gap-3">
    <div class="flex flex-col gap-1">
      <h6 class="text-sm font-medium text-n-slate-12">
        {{ t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.HEADER') }}
      </h6>
      <span class="text-sm text-n-slate-11">
        {{ t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.DESCRIPTION') }}
      </span>
    </div>

    <Input
      v-model="footerText"
      :placeholder="
        t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.TEXT_PLACEHOLDER')
      "
      custom-input-class="!bg-transparent dark:!bg-transparent"
    />

    <div
      v-for="(column, columnIndex) in columns"
      :key="columnIndex"
      class="flex flex-col gap-3 p-3 rounded-xl outline outline-1 outline-n-weak"
    >
      <div class="grid grid-cols-[1fr_auto] items-start gap-2">
        <Input
          v-model="column.name"
          :placeholder="
            t(
              'HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.COLUMNS.NAME_PLACEHOLDER'
            )
          "
          custom-input-class="!bg-transparent dark:!bg-transparent"
        />
        <Button
          v-if="columns.length > 1"
          icon="i-lucide-trash-2"
          color="slate"
          variant="ghost"
          size="sm"
          class="mt-1"
          :aria-label="
            t(
              'HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.COLUMNS.REMOVE'
            )
          "
          @click="removeColumn(columnIndex)"
        />
      </div>

      <div
        v-for="(link, linkIndex) in column.links"
        :key="linkIndex"
        class="grid grid-cols-[1fr_2fr_auto] items-start gap-2"
      >
        <Input
          v-model="link.label"
          :placeholder="
            t(
              'HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.LINKS.LABEL_PLACEHOLDER'
            )
          "
          :message="labelError(link)"
          :message-type="labelError(link) ? 'error' : 'info'"
          custom-input-class="!bg-transparent dark:!bg-transparent"
        />
        <Input
          v-model="link.url"
          type="url"
          :placeholder="
            t(
              'HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.LINKS.URL_PLACEHOLDER'
            )
          "
          :message="urlError(link)"
          :message-type="urlError(link) ? 'error' : 'info'"
          custom-input-class="!bg-transparent dark:!bg-transparent"
        />
        <Button
          icon="i-lucide-x"
          color="slate"
          variant="ghost"
          size="sm"
          class="mt-1"
          :aria-label="
            t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.LINKS.REMOVE')
          "
          @click="removeLink(column, linkIndex)"
        />
      </div>

      <div v-if="column.links.length < FOOTER_LINK_LIMIT">
        <Button
          :label="
            t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.LINKS.ADD')
          "
          icon="i-lucide-plus"
          color="slate"
          variant="faded"
          size="sm"
          @click="addLink(column)"
        />
      </div>
    </div>

    <div v-if="columns.length < FOOTER_COLUMN_LIMIT">
      <Button
        :label="
          t('HELP_CENTER.PORTAL_SETTINGS.LAYOUT_CONTENT.FOOTER.COLUMNS.ADD')
        "
        icon="i-lucide-plus"
        color="slate"
        variant="faded"
        size="sm"
        @click="addColumn"
      />
    </div>
  </section>
</template>
