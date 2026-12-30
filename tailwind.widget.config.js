const base = require('./tailwind.config');

module.exports = {
  ...base,
  content: [
    './app/javascript/widget/**/*.{vue,js}',
    './app/javascript/survey/**/*.{vue,js}',
    './app/javascript/shared/**/*.{vue,js}',
    './app/javascript/dashboard/components-next/avatar/**/*.vue',
    './app/javascript/dashboard/components-next/icon/**/*.{vue,js}',
    './app/javascript/dashboard/helper/inbox.js',
    // The Solar Hijri calendar of a date field in the pre-chat form
    './app/javascript/dashboard/components/ui/DatePicker/DateInput.vue',
    './app/javascript/dashboard/components/ui/DatePicker/components/Calendar*.vue',
    './app/javascript/dashboard/components-next/button/Button.vue',
  ],
};
