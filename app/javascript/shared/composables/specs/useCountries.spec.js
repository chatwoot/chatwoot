import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import countries from 'shared/constants/countries';
import { useCountries } from '../useCountries';

vi.mock('vue-i18n');

describe('useCountries', () => {
  const locale = ref('en');
  const nameOf = (list, code) => list.find(({ id }) => id === code).name;

  beforeEach(() => {
    locale.value = 'en';
    useI18n.mockReturnValue({ locale });
  });

  afterEach(() => vi.unstubAllGlobals());

  it('keeps the list and the saved names as they are in English', () => {
    const { localizedCountries, localizeCountryName } = useCountries();

    expect(localizedCountries.value).toBe(countries);
    expect(localizeCountryName('KR', 'South Korea')).toBe('South Korea');
  });

  it('follows the interface language', () => {
    const { localizedCountries, localizeCountryName } = useCountries();

    locale.value = 'fa';
    expect(nameOf(localizedCountries.value, 'DE')).toBe('آلمان');
    expect(localizeCountryName('de', 'Germany')).toBe('آلمان');

    locale.value = 'pt_BR';
    expect(nameOf(localizedCountries.value, 'DE')).toBe('Alemanha');
  });

  it('sorts by the translated name and keeps the English one for search', () => {
    locale.value = 'de';
    const { localizedCountries } = useCountries();
    const names = localizedCountries.value.map(({ name }) => name);

    expect(names).toEqual([...names].sort(new Intl.Collator('de').compare));
    expect(names.indexOf('Österreich')).toBeLessThan(names.indexOf('Polen'));
    expect(
      localizedCountries.value.find(({ id }) => id === 'AT').englishName
    ).toBe('Austria');
  });

  it('keeps the saved name when the code is missing or unknown', () => {
    locale.value = 'fa';
    const { localizeCountryName } = useCountries();

    expect(localizeCountryName('', 'Germany')).toBe('Germany');
    expect(localizeCountryName(undefined, 'Germany')).toBe('Germany');
    expect(localizeCountryName('Germany', 'Germany')).toBe('Germany');
    expect(localizeCountryName('DE', undefined)).toBeUndefined();
  });

  it('falls back to English in browsers without Intl.DisplayNames', () => {
    vi.stubGlobal('Intl', { ...Intl, NumberFormat: Intl.NumberFormat });
    Intl.DisplayNames = undefined;
    locale.value = 'fa';

    expect(useCountries().localizedCountries.value).toBe(countries);
  });
});
