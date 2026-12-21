import {
  compareLocalizedText,
  formatLocaleDate,
  formatLocaleNumber,
  includesPersianText,
  isPersianLocale,
  normalizeLocale,
  normalizePersianText,
  toLatinDigits,
  toPersianDigits,
} from '../localeHelper';

describe('localeHelper', () => {
  beforeAll(() => {
    document.documentElement.lang = 'en';
  });

  it('normalizes locale tags and detects Persian variants', () => {
    expect(normalizeLocale('fa_IR')).toBe('fa-IR');
    expect(isPersianLocale('fa')).toBe(true);
    expect(isPersianLocale('fa_IR')).toBe(true);
    expect(isPersianLocale('fa-AF')).toBe(true);
    expect(isPersianLocale('en')).toBe(false);
  });

  it('converts digits between Persian and Latin', () => {
    expect(toPersianDigits('Order 128')).toBe('Order ۱۲۸');
    expect(toLatinDigits('سفارش ۱۲۸')).toBe('سفارش 128');
  });

  it('formats Persian dates with the Jalali calendar and Persian digits', () => {
    const date = new Date(Date.UTC(2021, 1, 10, 12));
    expect(
      formatLocaleDate(date, { dateStyle: 'medium', timeZone: 'UTC' }, 'fa')
    ).toBe('۲۲ بهمن ۱۳۹۹');
    expect(
      formatLocaleDate(date, { dateStyle: 'medium', timeZone: 'UTC' }, 'en')
    ).toBe('Feb 10, 2021');
  });

  it('formats numbers for the active locale', () => {
    expect(formatLocaleNumber(1234567, {}, 'fa')).toContain('۱');
    expect(formatLocaleNumber(1234567, {}, 'fa')).not.toContain('1');
    expect(formatLocaleNumber(1234567, {}, 'en')).toBe('1,234,567');
  });

  it('normalizes Persian search variants', () => {
    expect(normalizePersianText('ياس كريمي')).toBe('یاس کریمی');
    expect(normalizePersianText('می‌شود')).toBe('می شود');
    expect(includesPersianText('یاس کریمی', 'ياس')).toBe(true);
    expect(includesPersianText('کامران', 'كامران')).toBe(true);
    expect(includesPersianText('می‌شود', 'می شود')).toBe(true);
    expect(includesPersianText('می‌شود', 'میشود')).toBe(true);
    expect(includesPersianText('سارا', 'بهار')).toBe(false);
  });

  it('sorts Persian names using Persian alphabetical order', () => {
    const names = ['پویا', 'بهار', 'آرش', 'کامران', 'ژیلا', 'یاس'];
    expect(
      names.slice().sort((a, b) => compareLocalizedText(a, b, 'fa'))
    ).toEqual(['آرش', 'بهار', 'پویا', 'ژیلا', 'کامران', 'یاس']);
  });
});
