import { computed } from 'vue';
import countries from 'shared/constants/countries';
import { useLocale } from './useLocale';

const translatedCountries = {};

const translateCountries = locale => {
  const names = new Intl.DisplayNames([locale], {
    type: 'region',
    fallback: 'none',
  });

  return countries
    .map(country => ({
      ...country,
      name: names.of(country.id) ?? country.name,
      englishName: country.name,
    }))
    .sort((a, b) => a.name.localeCompare(b.name, locale));
};

/**
 * Country names in the interface language, for display only.
 * Contacts are saved with the English name from `shared/constants/countries`.
 */
export function useCountries() {
  const { resolvedLocale } = useLocale();

  const localizedCountries = computed(() => {
    const locale = resolvedLocale.value;
    if (locale === 'en' || !Intl.DisplayNames) return countries;

    translatedCountries[locale] ??= translateCountries(locale);
    return translatedCountries[locale];
  });

  const localizeCountryName = (code, name) => {
    if (!name || localizedCountries.value === countries) return name;

    const countryCode = String(code).toUpperCase();
    const country = localizedCountries.value.find(c => c.id === countryCode);
    return country?.name ?? name;
  };

  return { localizedCountries, localizeCountryName };
}
