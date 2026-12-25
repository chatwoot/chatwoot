import { createI18n } from 'vue-i18n';

const DEFAULT_LOCALE = 'en';

// English is the fallback for every other locale, so it ships with the app.
const englishFiles = import.meta.glob('./locale/en/*.json', {
  eager: true,
  import: 'default',
});

// One line per other dashboard locale enabled in config/initializers/languages.rb.
// A locale enabled there but missing here renders in English until its line is added.
// vite.config.ts builds each locale into one chunk, which loads on first use.
const localeFiles = import.meta.glob(
  [
    './locale/ar/*.json',
    './locale/bg/*.json',
    './locale/ca/*.json',
    './locale/cs/*.json',
    './locale/da/*.json',
    './locale/de/*.json',
    './locale/el/*.json',
    './locale/es/*.json',
    './locale/et/*.json',
    './locale/fa/*.json',
    './locale/fi/*.json',
    './locale/fr/*.json',
    './locale/he/*.json',
    './locale/hr/*.json',
    './locale/hu/*.json',
    './locale/id/*.json',
    './locale/is/*.json',
    './locale/it/*.json',
    './locale/ja/*.json',
    './locale/ko/*.json',
    './locale/lt/*.json',
    './locale/lv/*.json',
    './locale/ml/*.json',
    './locale/nl/*.json',
    './locale/no/*.json',
    './locale/pl/*.json',
    './locale/pt/*.json',
    './locale/pt_BR/*.json',
    './locale/ro/*.json',
    './locale/ru/*.json',
    './locale/sk/*.json',
    './locale/sl/*.json',
    './locale/sr/*.json',
    './locale/sv/*.json',
    './locale/ta/*.json',
    './locale/th/*.json',
    './locale/tr/*.json',
    './locale/uk/*.json',
    './locale/uz/*.json',
    './locale/vi/*.json',
    './locale/zh_CN/*.json',
    './locale/zh_TW/*.json',
  ],
  { import: 'default' }
);

const localeFromPath = path => path.split('/')[2];

export const supportedLocales = [
  DEFAULT_LOCALE,
  ...new Set(Object.keys(localeFiles).map(localeFromPath)),
];

export const englishMessages = Object.assign(
  {},
  ...Object.values(englishFiles)
);

export const loadMessages = async locale => {
  const paths = Object.keys(localeFiles).filter(
    path => localeFromPath(path) === locale
  );
  const files = await Promise.all(paths.map(path => localeFiles[path]()));
  return Object.assign({}, ...files);
};

const i18n = createI18n({
  legacy: false, // https://github.com/intlify/vue-i18n/issues/1902
  locale: DEFAULT_LOCALE,
  fallbackLocale: DEFAULT_LOCALE,
  messages: { [DEFAULT_LOCALE]: englishMessages },
});

let requestedLocale = DEFAULT_LOCALE;

export const setLocale = async locale => {
  requestedLocale = locale;

  if (!i18n.global.availableLocales.includes(locale)) {
    i18n.global.setLocaleMessage(locale, await loadMessages(locale));
  }

  // Another locale may have been requested while this one was loading.
  if (requestedLocale === locale) {
    i18n.global.locale.value = locale;
  }
};

export default i18n;
