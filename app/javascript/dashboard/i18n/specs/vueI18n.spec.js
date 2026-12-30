import { nextTick } from 'vue';
import { config, mount } from '@vue/test-utils';
import { createI18n, I18nT, useI18n } from 'vue-i18n';
import {
  englishMessages,
  loadMessages,
  supportedLocales,
} from 'dashboard/i18n';
import widgetMessages from 'widget/i18n';
import surveyMessages from 'survey/i18n';

const originalPlugins = config.global.plugins;

const lazyLocales = supportedLocales.filter(locale => locale !== 'en');
const lazyMessages = await Promise.all(lazyLocales.map(loadMessages));
const dashboardMessages = {
  en: englishMessages,
  ...Object.fromEntries(
    lazyLocales.map((locale, index) => [locale, lazyMessages[index]])
  ),
};

const collectMessages = (value, key, collected) => {
  if (typeof value === 'string') {
    collected.push([key, value]);
  } else if (value && typeof value === 'object') {
    Object.entries(value).forEach(([childKey, child]) => {
      collectMessages(child, key ? `${key}.${childKey}` : childKey, collected);
    });
  }
  return collected;
};

describe.each([
  ['dashboard', dashboardMessages],
  ['widget', widgetMessages],
  ['survey', surveyMessages],
])('%s messages', (app, bundledMessages) => {
  const { rt } = createI18n({
    legacy: false,
    locale: 'en',
    warnHtmlMessage: false,
  }).global;

  it.each(Object.entries(bundledMessages))(
    'compile in %s',
    (locale, localeMessages) => {
      const broken = [];

      collectMessages(localeMessages, '', []).forEach(([key, message]) => {
        try {
          rt(message);
        } catch (error) {
          broken.push(key);
        }
      });

      expect(broken).toEqual([]);
    }
  );

  it('do not use the modulo interpolation that Vue I18n 10 dropped', () => {
    const modulo = [];

    Object.entries(bundledMessages).forEach(([locale, localeMessages]) => {
      collectMessages(localeMessages, '', []).forEach(([key, message]) => {
        if (message.includes('%{')) modulo.push(`${locale} ${key}`);
      });
    });

    expect(modulo).toEqual([]);
  });
});

const messages = {
  en: {
    GREETING: 'Hello {name}',
    ONLY_ENGLISH: 'Only in English',
    CONVERSATIONS:
      'No conversations | {count} conversation | {count} conversations',
    ASSIGN:
      'Assign {count} conversation to {agent} | Assign {count} conversations to {agent}',
    DELETE_WARNING: '<strong>{name}</strong> will be deleted',
  },
  ar: { GREETING: 'مرحبا {name}' },
  pt_BR: { GREETING: 'Olá {name}' },
};

const LocaleProbe = {
  components: { I18nT },
  props: {
    count: { type: Number, default: 1 },
    agent: { type: String, default: 'Mira' },
  },
  setup() {
    const { t, te } = useI18n();
    return { t, te };
  },
  methods: {
    setLocale(locale) {
      this.$root.$i18n.locale = locale;
    },
  },
  template: `
    <div>
      <h1>{{ $t('GREETING', { name: agent }) }}</h1>
      <h2>{{ t('ONLY_ENGLISH') }}</h2>
      <I18nT keypath="ASSIGN" tag="p" scope="global" :plural="count">
        <template #count><b>{{ count }}</b></template>
        <template #agent><em>{{ agent }}</em></template>
      </I18nT>
    </div>
  `,
};

const mountProbe = options => {
  config.global.plugins = [
    createI18n({
      legacy: false,
      locale: 'en',
      messages,
      missingWarn: false,
      fallbackWarn: false,
      warnHtmlMessage: false,
      ...options,
    }),
  ];
  return mount(LocaleProbe);
};

describe('Vue I18n', () => {
  let wrapper;

  afterEach(() => {
    wrapper.unmount();
    config.global.plugins = originalPlugins;
  });

  it.each([
    ['the dashboard fallback locale', { fallbackLocale: 'en' }],
    ['no fallback locale, as in the widget and survey', {}],
  ])('falls back to English with %s', async (description, options) => {
    wrapper = mountProbe(options);

    wrapper.vm.setLocale('pt_BR');
    await nextTick();

    expect(wrapper.find('h2').text()).toBe('Only in English');
    expect(wrapper.vm.te('ONLY_ENGLISH')).toBe(true);
    expect(wrapper.vm.te('ONLY_ENGLISH', 'pt_BR')).toBe(false);
  });

  describe('with the dashboard options', () => {
    beforeEach(() => {
      wrapper = mountProbe({ fallbackLocale: 'en' });
    });

    it.each([
      ['ar', 'مرحبا Mira'],
      ['pt_BR', 'Olá Mira'],
    ])('switches to %s through $i18n.locale', async (locale, greeting) => {
      expect(wrapper.find('h1').text()).toBe('Hello Mira');

      wrapper.vm.setLocale(locale);
      await nextTick();

      expect(wrapper.find('h1').text()).toBe(greeting);
    });

    it('returns the key when no locale has the message', () => {
      expect(wrapper.vm.t('NOT_TRANSLATED.ANYWHERE')).toBe(
        'NOT_TRANSLATED.ANYWHERE'
      );
      expect(wrapper.vm.te('NOT_TRANSLATED.ANYWHERE')).toBe(false);
    });

    it.each([
      [0, 'No conversations'],
      [1, '1 conversation'],
      [5, '5 conversations'],
    ])('pluralizes a count of %s', (count, expected) => {
      expect(wrapper.vm.t('CONVERSATIONS', count)).toBe(expected);
      expect(wrapper.vm.t('CONVERSATIONS', { count }, count)).toBe(expected);
    });

    it('renders slots inside a pluralized I18nT message', async () => {
      expect(wrapper.find('p').html()).toBe(
        '<p>Assign <b>1</b> conversation to <em>Mira</em></p>'
      );

      await wrapper.setProps({ count: 3 });

      expect(wrapper.find('p').html()).toBe(
        '<p>Assign <b>3</b> conversations to <em>Mira</em></p>'
      );
    });

    it('keeps the markup of a message around its interpolated value', () => {
      expect(wrapper.vm.t('DELETE_WARNING', { name: 'Mira' })).toBe(
        '<strong>Mira</strong> will be deleted'
      );
    });
  });
});
