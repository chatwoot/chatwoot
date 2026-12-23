<script setup>
import { onUnmounted } from 'vue';
import { useStyleTag } from '@vueuse/core';
import { useStore } from 'vuex';
import widgetStyles from 'widget/assets/scss/woot.scss?inline';

const widgetColor = defineModel({ type: String, default: '#1f93ff' });

const store = useStore();

useStyleTag(widgetStyles);

store.registerModule('appConfig', {
  namespaced: true,
  getters: { getWidgetColor: () => widgetColor.value },
});

onUnmounted(() => store.unregisterModule('appConfig'));
</script>

<template>
  <div class="w-full">
    <input
      v-model="widgetColor"
      type="color"
      class="reset-base"
      :aria-label="
        $t('INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_COLOR_LABEL')
      "
    />
  </div>
</template>
