import languagesConfig from '../../../../../config/initializers/languages.rb?raw';
import i18n, {
  englishMessages,
  loadMessages,
  setLocale,
  supportedLocales,
} from '../index';
import frenchSettings from '../locale/fr/settings.json';
import germanSettings from '../locale/de/settings.json';

const localeFiles = import.meta.glob('../locale/*/*.json', {
  eager: true,
  import: 'default',
});

describe('dashboard i18n', () => {
  it('supports exactly the locales enabled in the backend', () => {
    const enabledLocales = Array.from(
      languagesConfig.matchAll(/iso_639_1_code: '([^']+)', enabled: true/g),
      match => match[1]
    );

    expect([...supportedLocales].sort()).toEqual(enabledLocales.sort());
  });

  it.each(supportedLocales)(
    'merges every file of %s without overwriting a key',
    async locale => {
      const messages =
        locale === 'en' ? englishMessages : await loadMessages(locale);

      Object.entries(localeFiles)
        .filter(([path]) => path.split('/')[2] === locale)
        .forEach(([path, translations]) => {
          Object.entries(translations).forEach(([key, value]) => {
            expect(messages[key], `${path} ${key}`).toEqual(value);
          });
        });
    }
  );

  describe('setLocale', () => {
    const { locale: activeLocale, tm } = i18n.global;

    afterEach(() => setLocale('en'));

    it('loads the messages of a locale before switching to it', async () => {
      const switched = setLocale('fr');
      expect(activeLocale.value).toBe('en');

      await switched;

      expect(activeLocale.value).toBe('fr');
      expect(tm('PROFILE_SETTINGS')).toEqual(frenchSettings.PROFILE_SETTINGS);
    });

    it('keeps the last requested locale when an earlier one loads later', async () => {
      const slow = setLocale('de');
      await setLocale('en');
      await slow;

      expect(activeLocale.value).toBe('en');
      expect(i18n.global.getLocaleMessage('de').PROFILE_SETTINGS).toEqual(
        germanSettings.PROFILE_SETTINGS
      );
    });

    it('renders English for a locale without translations', async () => {
      await setLocale('xx');

      expect(activeLocale.value).toBe('xx');
      expect(tm('PROFILE_SETTINGS')).toEqual(englishMessages.PROFILE_SETTINGS);
    });
  });
});
