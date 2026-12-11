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
  ],
};
