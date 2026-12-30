import fromUnixTime from 'date-fns/fromUnixTime';
import format from 'date-fns/format';
import isToday from 'date-fns/isToday';
import isYesterday from 'date-fns/isYesterday';
import { endOfDay, getUnixTime, isValid, parseISO, startOfDay } from 'date-fns';
import {
  formatLocaleDate,
  getDocumentLocale,
  isPersianLocale,
} from './localeHelper';

export const formatUnixDate = (date, dateFormat = 'MMM dd, yyyy') => {
  const unixDate = fromUnixTime(date);
  return format(unixDate, dateFormat);
};

// Stable, parseable grouping key for message date separators.
export const formatUnixDateKey = date =>
  format(fromUnixTime(date), 'yyyy-MM-dd');

export const formatDate = ({ date, todayText, yesterdayText }) => {
  if (!date) return date;

  const dateValue = typeof date === 'string' ? parseISO(date) : new Date(date);
  if (!isValid(dateValue)) return date;
  if (isToday(dateValue)) return todayText;
  if (isYesterday(dateValue)) return yesterdayText;
  if (isPersianLocale(getDocumentLocale())) {
    return formatLocaleDate(dateValue, {
      year: 'numeric',
      month: 'long',
      day: 'numeric',
    });
  }
  return format(dateValue, 'MMM dd, yyyy');
};

export const isTimeAfter = (h1, m1, h2, m2) => {
  if (h1 < h2) {
    return false;
  }

  if (h1 === h2) {
    return m1 >= m2;
  }

  return true;
};

/** Get start of day as a UNIX timestamp */
export const getUnixStartOfDay = date => getUnixTime(startOfDay(date));

/** Get end of day as a UNIX timestamp */
export const getUnixEndOfDay = date => getUnixTime(endOfDay(date));

export const generateRelativeTime = (value, unit, languageCode) => {
  const code = languageCode?.replace(/_/g, '-'); // Hacky fix we need to handle it from source
  const rtf = new Intl.RelativeTimeFormat(code, {
    numeric: 'auto',
  });
  return rtf.format(value, unit);
};
