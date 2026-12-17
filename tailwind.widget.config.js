const baseConfig = require('./tailwind.config');

// The widget stylesheet is embedded on customer sites, so only scan sources that can
// contribute classes to that bundle instead of the complete dashboard and portal.
module.exports = {
  ...baseConfig,
  content: [
    './app/javascript/widget/**/*.{vue,js,ts}',
    './app/javascript/shared/**/*.{vue,js,ts}',
    './app/views/widgets/**/*.erb',
  ],
};
