import './design-system/showcase.scss';
import { defineSetupVue3 } from '@chatwoot/showcase/client';
import widgetEnglish from 'widget/i18n/locale/en.json';
import { createI18n } from 'vue-i18n';
import axios from 'axios';
import { createPinia } from 'pinia';
import { createMemoryHistory, createRouter } from 'vue-router';
import { sync } from 'vuex-router-sync';
import { vResizeObserver } from '@vueuse/components';
import store from 'dashboard/store';
import FloatingVue from 'floating-vue';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import { domPurifyConfig } from 'shared/helpers/HTMLSanitizer.js';
import { directive as onClickaway } from 'vue3-click-away';

function mergeMessages(...sources) {
  return sources.reduce((acc, src) => {
    Object.keys(src).forEach(key => {
      if (
        acc[key] &&
        typeof acc[key] === 'object' &&
        typeof src[key] === 'object'
      ) {
        acc[key] = mergeMessages(acc[key], src[key]);
      } else {
        acc[key] = src[key];
      }
    });
    return acc;
  }, {});
}

const dashboardEnglish = Object.assign(
  {},
  ...Object.values(
    import.meta.glob('./dashboard/i18n/locale/en/*.json', {
      eager: true,
      import: 'default',
    })
  )
);

const i18n = createI18n({
  legacy: false, // https://github.com/intlify/vue-i18n/issues/1902
  locale: 'en',
  fallbackLocale: 'en',
  messages: {
    en: mergeMessages(
      structuredClone(dashboardEnglish),
      structuredClone(widgetEnglish)
    ),
  },
});

const StoryPage = { render: () => null };

const router = createRouter({
  history: createMemoryHistory(),
  routes: [{ path: '/:pathMatch(.*)*', component: StoryPage }],
});

const resolveRoute = router.resolve;

router.resolve = (to, currentLocation) => {
  if (to?.name && !router.hasRoute(to.name)) {
    router.addRoute({
      name: to.name,
      path: `/${String(to.name)}`,
      component: StoryPage,
    });
  }
  return resolveRoute(to, currentLocation);
};

sync(store, router);

window.axios = axios.create({ adapter: () => new Promise(() => {}) });
window.chatwootConfig = { hostURL: window.location.origin };

export const setupVue3 = defineSetupVue3(({ app }) => {
  app.use(store);
  app.use(createPinia());
  app.use(router);
  app.use(i18n);
  app.use(FloatingVue, {
    instantMove: true,
    arrowOverflow: false,
    disposeTimeout: 5000000,
  });

  app.directive('resize', vResizeObserver);
  app.use(VueDOMPurifyHTML, domPurifyConfig);
  app.directive('on-clickaway', onClickaway);
});
