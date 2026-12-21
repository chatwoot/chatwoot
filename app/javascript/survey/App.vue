<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { getLanguageDirection } from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import { normalizeLocale } from 'shared/helpers/localeHelper';
import Response from './views/Response.vue';

const { locale } = useI18n();
const language = computed(() => normalizeLocale(locale.value || 'en'));
const direction = computed(() =>
  getLanguageDirection(language.value.split('-')[0]) ? 'rtl' : 'ltr'
);

watch(
  [direction, language],
  ([dir, lang]) => {
    document.documentElement.dir = dir;
    document.documentElement.lang = lang;
  },
  { immediate: true }
);
</script>

<template>
  <div
    id="app"
    :dir="direction"
    :lang="language"
    class="woot-survey-wrap min-h-screen"
  >
    <Response />
  </div>
</template>

<style lang="scss">
@config '../../../tailwind.widget.config.js';
@import './assets/scss/woot.scss';
</style>
