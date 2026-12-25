import { defineConfig } from 'vite';
import ruby from 'vite-plugin-ruby';
import vue from '@vitejs/plugin-vue';
import { aliases } from './vite.shared';
import yaml from '@rollup/plugin-yaml';

// English ships with the app. Every other dashboard locale loads on demand, so
// its files go into one chunk and a page needs a single request for it.
const LAZY_LOCALE_FILE = /dashboard\/i18n\/locale\/(?!en\/)([^/]+)\//;

const localeChunkName = (id: string) => {
  const locale = id.match(LAZY_LOCALE_FILE)?.[1];
  return locale ? `locale-${locale}` : null;
};

// Large libraries that only the dashboard uses and that rarely change. In their
// own chunk they stay in the browser cache when a deploy changes the app code.
const DASHBOARD_VENDOR_FILE =
  /node_modules\/(@lk77\/vue3-color|highlight\.js|libphonenumber-js|sortablejs|wavesurfer\.js)\/.*\.js$/;

export default defineConfig({
  plugins: [ruby(), vue(), yaml()],
  css: {
    preprocessorOptions: {
      scss: {
        api: 'modern-compiler',
      },
    },
  },
  build: {
    rolldownOptions: {
      output: {
        codeSplitting: {
          groups: [
            { name: localeChunkName },
            {
              name: 'dashboard-vendor',
              test: DASHBOARD_VENDOR_FILE,
              includeDependenciesRecursively: false,
            },
          ],
        },
      },
    },
  },
  resolve: { alias: aliases },
});
