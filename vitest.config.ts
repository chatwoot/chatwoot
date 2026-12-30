/// <reference types="vitest" />
import path from 'path';
import { configDefaults, defineConfig } from 'vitest/config';
import vue from '@vitejs/plugin-vue';
import { aliases } from './vite.shared';
import { sharedWorkerSpecs } from './vitest.sharedWorkerSpecs';
import yaml from '@rollup/plugin-yaml';

export default defineConfig({
  plugins: [vue(), yaml()],
  resolve: {
    alias: { ...aliases, 'test-i18n': path.resolve('./vitest.i18n.js') },
  },
  test: {
    environment: 'jsdom',
    // `--changed` follows imports, so list the files that affect every spec
    // without being imported by it.
    forceRerunTriggers: [
      ...configDefaults.forceRerunTriggers,
      '**/pnpm-lock.yaml',
      '**/vite.shared.ts',
      '**/vitest.setup.js',
      '**/config/initializers/languages.rb',
      '**/vitest.sharedWorkerSpecs.ts',
    ],
    projects: [
      {
        test: {
          name: 'isolated',
          include: ['app/**/*.{test,spec}.?(c|m)[jt]s?(x)'],
          exclude: sharedWorkerSpecs,
        },
      },
      {
        test: {
          name: 'shared-workers',
          include: sharedWorkerSpecs,
          isolate: false,
        },
      },
    ],
    coverage: {
      reporter: ['lcov', 'text'],
      include: ['app/**/*.js', 'app/**/*.vue'],
      exclude: [
        'app/**/*.@(spec|stories|routes).js',
        '**/specs/**/*',
        '**/i18n/**/*',
      ],
    },
    globals: true,
    outputFile: 'coverage/sonar-report.xml',
    pool: 'threads',
    server: {
      deps: {
        inline: ['tinykeys'],
      },
    },
    setupFiles: ['fake-indexeddb/auto', 'vitest.setup.js'],
    mockReset: true,
    clearMocks: true,
  },
});
