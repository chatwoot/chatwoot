const PERSIAN_DIGITS = '۰۱۲۳۴۵۶۷۸۹';

const formatCache = new Map();
const numberCache = new Map();

export const normalizeLocale = (locale = 'en') =>
  String(locale || 'en').replace(/_/g, '-');

export const isPersianLocale = (locale = '') =>
  /^fa(?:-|$)/i.test(normalizeLocale(locale));

/**
 * The document language is the single source of truth for locale-aware helpers
 * that run outside a Vue setup (formatters, sorters, plain stores).
 * Falls back to English in unit tests and non-browser environments.
 */
export const getDocumentLocale = () => {
  if (typeof document === 'undefined') return 'en';
  return document.documentElement.lang || 'en';
};

export const toPersianDigits = value =>
  String(value ?? '').replace(/[0-9٠-٩]/g, digit => {
    const code = digit.charCodeAt(0);
    if (code <= 0x39) return PERSIAN_DIGITS[code - 0x30];
    const index = code >= 0x06f0 ? code - 0x06f0 : code - 0x0660;
    return PERSIAN_DIGITS[index] || digit;
  });

export const toLatinDigits = value =>
  String(value ?? '')
    .replace(/[۰-۹]/g, digit => String(digit.charCodeAt(0) - 0x06f0))
    .replace(/[٠-٩]/g, digit => String(digit.charCodeAt(0) - 0x0660));

const toDate = value => {
  if (value instanceof Date) return value;
  if (typeof value === 'number') return new Date(value);
  if (typeof value === 'string' && value.trim()) return new Date(value);
  return new Date(NaN);
};

const getFormatter = (locale, options) => {
  const normalizedLocale = isPersianLocale(locale)
    ? 'fa-IR'
    : normalizeLocale(locale);
  const key = `${normalizedLocale}/${JSON.stringify(options)}`;
  if (!formatCache.has(key)) {
    const DateTimeFormat = options.IntlDateTimeFormat || Intl.DateTimeFormat;
    const { IntlDateTimeFormat, ...intlOptions } = options;
    formatCache.set(key, new DateTimeFormat(normalizedLocale, intlOptions));
  }
  return formatCache.get(key);
};

/**
 * Formats a date using the active locale. Persian uses the Solar Hijri
 * (Jalali) calendar and Persian digits; other locales keep Gregorian dates so
 * mixed-calendar UIs remain consistent with their existing behaviour.
 */
export const formatLocaleDate = (
  value,
  options = { dateStyle: 'medium' },
  locale = getDocumentLocale()
) => {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return '';
  return getFormatter(locale, {
    ...options,
    calendar:
      options.calendar || (isPersianLocale(locale) ? 'persian' : 'gregory'),
  }).format(date);
};

export const formatLocaleNumber = (
  value,
  options = {},
  locale = getDocumentLocale()
) => {
  if (value === null || value === undefined || Number.isNaN(Number(value))) {
    return '';
  }
  const normalizedLocale = isPersianLocale(locale)
    ? 'fa-IR'
    : normalizeLocale(locale);
  const key = `${normalizedLocale}/${JSON.stringify(options)}`;
  if (!numberCache.has(key)) {
    numberCache.set(key, new Intl.NumberFormat(normalizedLocale, options));
  }
  return numberCache.get(key).format(Number(value));
};

export const formatLocaleTime = (
  value,
  options = { hour: '2-digit', minute: '2-digit' },
  locale = getDocumentLocale()
) => {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return '';
  return getFormatter(locale, options).format(date);
};

export const formatLocaleDateTime = (
  value,
  options = { dateStyle: 'medium', timeStyle: 'short' },
  locale = getDocumentLocale()
) => {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return '';
  return getFormatter(locale, {
    ...options,
    calendar:
      options.calendar || (isPersianLocale(locale) ? 'persian' : 'gregory'),
  }).format(date);
};

const hasToken = (pattern, tokens) =>
  new RegExp(`(?:^|[^A-Za-z])(?:${tokens})(?=$|[^A-Za-z])`).test(pattern);

/**
 * Maps date-fns style format strings used across Chatwoot to an Intl
 * equivalent. Only the granularity of the request matters here: Persian
 * month names, weekday names, field order and the calendar itself come from
 * Intl rather than from the original English token string.
 */
export const formatLocaleByPattern = (
  value,
  pattern = 'MMM d, yyyy',
  locale = getDocumentLocale()
) => {
  const date = toDate(value);
  if (Number.isNaN(date.getTime())) return '';
  if (!isPersianLocale(locale)) return null;

  const hasYear = hasToken(pattern, 'yyyy|yy|y');
  const hasDay = hasToken(pattern, 'dd|d');
  const hasMonth = hasToken(pattern, 'MMMM|MMM|MM|M|LLLL|LLL|LL|L');
  const hasWeekday = hasToken(pattern, 'EEEE|EEE|EE|E|iiii|iii|ii|i');
  const hasTime = hasToken(pattern, 'HH|H|hh|h|mm|m|ss|s|a');
  const onlyTime = hasTime && !hasYear && !hasDay && !hasMonth && !hasWeekday;

  if (onlyTime) {
    return formatLocaleTime(
      date,
      { hour: '2-digit', minute: '2-digit' },
      locale
    );
  }

  const dateOptions = {};
  if (hasYear) dateOptions.year = 'numeric';
  if (hasMonth) dateOptions.month = 'long';
  if (hasDay) dateOptions.day = 'numeric';
  if (hasWeekday) {
    dateOptions.weekday =
      pattern.includes('EEEE') || pattern.includes('iiii') ? 'long' : 'short';
  }
  if (!hasYear && !hasMonth && !hasDay && !hasWeekday) {
    dateOptions.year = 'numeric';
    dateOptions.month = 'long';
    dateOptions.day = 'numeric';
  }
  if (hasTime) {
    dateOptions.hour = '2-digit';
    dateOptions.minute = '2-digit';
  }
  return formatLocaleDate(date, dateOptions, locale);
};

/**
 * Persian text normalization used for search and sorting.
 * Unifies Arabic/Persian letter variants, digit scripts, diacritics and
 * ZWNJ/whitespace so queries match regardless of keyboard/layout habits.
 */
export const normalizePersianText = (value = '') =>
  String(value ?? '')
    .normalize('NFC')
    .toLowerCase()
    .replace(/[يىئ]/g, 'ی')
    .replace(/ك/g, 'ک')
    .replace(/[ةۀ]/g, 'ه')
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/ؤ/g, 'و')
    .replace(/[\u064B-\u065F\u0670]/g, '')
    .replace(/\u0640/g, '')
    .replace(/[۰-۹]/g, digit => String(digit.charCodeAt(0) - 0x06f0))
    .replace(/[٠-٩]/g, digit => String(digit.charCodeAt(0) - 0x0660))
    .replace(/[\u200c\u200d]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();

/**
 * Whitespace/ZWNJ-insensitive key for "contains" matching:
 * «می‌شود»، «می شود» and «میشود» all produce the same key.
 */
export const getPersianSearchKey = value =>
  normalizePersianText(value).replace(/\s+/g, '');

export const includesPersianText = (haystack, needle) => {
  const query = getPersianSearchKey(needle);
  if (!query) return true;
  return getPersianSearchKey(haystack).includes(query);
};

const collatorCache = new Map();

export const compareLocalizedText = (
  a = '',
  b = '',
  locale = getDocumentLocale()
) => {
  const normalizedLocale = isPersianLocale(locale)
    ? 'fa-IR'
    : normalizeLocale(locale);
  if (!collatorCache.has(normalizedLocale)) {
    collatorCache.set(
      normalizedLocale,
      new Intl.Collator(normalizedLocale, {
        numeric: true,
        sensitivity: 'base',
      })
    );
  }
  const collator = collatorCache.get(normalizedLocale);
  const result = collator.compare(
    normalizePersianText(a),
    normalizePersianText(b)
  );
  if (result !== 0) return result;
  // Fall back to raw values so words that normalize to the same key keep a
  // stable order instead of comparing equal.
  return String(a).localeCompare(String(b), normalizedLocale, {
    numeric: true,
    sensitivity: 'base',
  });
};
