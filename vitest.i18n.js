import { config } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { englishMessages } from 'dashboard/i18n';
import FloatingVue from 'floating-vue';

/**
 * Replaces the empty i18n instance from the global setup with the real
 * English messages. Call it at the top of the spec, outside of hooks.
 * See vitest.setup.js.
 */
export function withFullI18n() {
  const i18n = createI18n({
    legacy: false,
    locale: 'en',
    messages: { en: englishMessages },
  });

  config.global.plugins = [i18n, FloatingVue];

  return i18n;
}
