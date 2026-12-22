// Only Vietnamese and English are bundled. Importing all ~43 locales eagerly put
// ~11 MB of translations into the dashboard bundle that every user downloaded.
// Any other selected locale falls back to English through vue-i18n.
import en from './locale/en';
import vi from './locale/vi';

export default {
  en,
  vi,
};
