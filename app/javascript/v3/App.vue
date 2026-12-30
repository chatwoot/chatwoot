<script>
import SnackbarContainer from './components/SnackBar/Container.vue';
import { getLanguageDirection } from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import { normalizeLocale } from 'shared/helpers/localeHelper';

export default {
  components: { SnackbarContainer },
  data() {
    return { theme: 'light' };
  },
  computed: {
    currentLocale() {
      return normalizeLocale(this.$root.$i18n?.locale || 'en');
    },
    direction() {
      return getLanguageDirection(this.currentLocale.split('-')[0])
        ? 'rtl'
        : 'ltr';
    },
  },
  watch: {
    currentLocale(locale) {
      this.syncDocumentLanguage(locale);
    },
  },
  mounted() {
    this.setColorTheme();
    this.listenToThemeChanges();
    this.setLocale(window.chatwootConfig.selectedLocale);
  },
  methods: {
    setColorTheme() {
      if (window.matchMedia('(prefers-color-scheme: dark)').matches) {
        this.theme = 'dark';
        document.documentElement.classList.add('dark');
      } else {
        this.theme = 'light';
        document.documentElement.classList.remove('dark');
      }
    },
    listenToThemeChanges() {
      const mql = window.matchMedia('(prefers-color-scheme: dark)');

      mql.onchange = e => {
        if (e.matches) {
          this.theme = 'dark';
          document.documentElement.classList.add('dark');
        } else {
          this.theme = 'light';
          document.documentElement.classList.remove('dark');
        }
      };
    },
    setLocale(locale) {
      if (locale) {
        this.$root.$i18n.locale = locale;
        this.syncDocumentLanguage(locale);
      }
    },
    syncDocumentLanguage(locale) {
      const normalizedLocale = normalizeLocale(locale);
      document.documentElement.lang = normalizedLocale;
      document.documentElement.dir = getLanguageDirection(
        normalizedLocale.split('-')[0]
      )
        ? 'rtl'
        : 'ltr';
    },
  },
};
</script>

<template>
  <div
    class="h-full min-h-screen w-full antialiased"
    :class="theme"
    :dir="direction"
    :lang="currentLocale"
  >
    <router-view />
    <SnackbarContainer />
  </div>
</template>

<style lang="scss">
@tailwind base;
@tailwind components;
@tailwind utilities;

@import '../dashboard/assets/scss/next-colors';
@import '../shared/assets/fonts/vazirmatn';

html,
body {
  font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto,
    Oxygen-Sans, Ubuntu, Cantarell, 'Helvetica Neue', sans-serif;
  @apply h-full w-full;

  input,
  select {
    outline: none;
  }
}

.text-link {
  @apply text-n-brand font-medium hover:text-n-blue-10;
}

.v-popper--theme-tooltip .v-popper__inner {
  background: black !important;
  font-size: 0.75rem;
  padding: 4px 8px !important;
  border-radius: 6px;
  font-weight: 400;
}

.v-popper--theme-tooltip .v-popper__arrow-container {
  display: none;
}
</style>
