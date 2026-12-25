import {
  toJalaali,
  toGregorian,
  jalaaliMonthLength,
  isValidJalaaliDate,
} from 'jalaali-js';
import { toLatinDigits, toPersianDigits } from './localeHelper';

const JALALI_WEEKDAYS = ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج']; // Saturday → Friday

const pad = value => String(value).padStart(2, '0');

export const getJalaliParts = date => {
  const source = date instanceof Date ? date : new Date(date);
  return toJalaali(
    source.getFullYear(),
    source.getMonth() + 1,
    source.getDate()
  );
};

export const fromJalali = ({ jy, jm, jd }) => {
  const { gy, gm, gd } = toGregorian(jy, jm, jd);
  return new Date(gy, gm - 1, gd);
};

export const startOfJalaliMonth = date => {
  const { jy, jm } = getJalaliParts(date);
  return fromJalali({ jy, jm, jd: 1 });
};

export const addJalaliMonths = (date, amount) => {
  const { jy, jm } = getJalaliParts(date);
  const monthIndex = jy * 12 + (jm - 1) + amount;
  const year = Math.floor(monthIndex / 12);
  const month = ((monthIndex % 12) + 12) % 12;
  return fromJalali({ jy: year, jm: month + 1, jd: 1 });
};

export const isSameJalaliMonth = (a, b) => {
  const first = getJalaliParts(a);
  const second = getJalaliParts(b);
  return first.jy === second.jy && first.jm === second.jm;
};

export const getJalaliMonthLength = (jy, jm) => jalaaliMonthLength(jy, jm);

export const getJalaliDay = date => getJalaliParts(date).jd;

export const getJalaliYear = date => getJalaliParts(date).jy;

export const getJalaliMonth = date => getJalaliParts(date).jm;

export const getJalaliWeekNumber = date => {
  const { jy } = getJalaliParts(date);
  const firstDayOfYear = fromJalali({ jy, jm: 1, jd: 1 });
  const currentDay = new Date(date);
  const toUtcDay = day =>
    Date.UTC(day.getFullYear(), day.getMonth(), day.getDate());
  const dayOfYear =
    Math.round((toUtcDay(currentDay) - toUtcDay(firstDayOfYear)) / 86400000) +
    1;
  const leadingDays = (firstDayOfYear.getDay() + 1) % 7; // Saturday first
  return Math.ceil((dayOfYear + leadingDays) / 7);
};

export const getJalaliMonthGrid = date => {
  const { jy, jm } = getJalaliParts(date);
  const firstDay = fromJalali({ jy, jm, jd: 1 });
  // JavaScript weeks start on Sunday; the Iranian week starts on Saturday.
  const leadingDays = (firstDay.getDay() + 1) % 7;
  const gridStart = new Date(firstDay);
  gridStart.setDate(firstDay.getDate() - leadingDays);

  return Array.from({ length: 6 }, (_week, weekIndex) =>
    Array.from({ length: 7 }, (_day, dayIndex) => {
      const day = new Date(gridStart);
      day.setDate(gridStart.getDate() + weekIndex * 7 + dayIndex);
      return day;
    })
  );
};

export const formatJalaliMonthName = date =>
  new Intl.DateTimeFormat('fa-IR', {
    month: 'long',
    calendar: 'persian',
  }).format(date instanceof Date ? date : new Date(date));

export const formatJalaliYear = date => toPersianDigits(getJalaliYear(date));

export const formatJalaliDay = date => toPersianDigits(getJalaliDay(date));

export const formatJalaliDigits = value => toPersianDigits(value);

export const getJalaliWeekLabels = () => JALALI_WEEKDAYS;

export const formatJalaliInput = date => {
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) return '';
  const { jy, jm, jd } = getJalaliParts(date);
  return toPersianDigits(`${jy}/${pad(jm)}/${pad(jd)}`);
};

export const parseJalaliInput = value => {
  const normalized = toLatinDigits(String(value || '').trim());
  const match = normalized.match(/^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$/);
  if (!match) return null;

  const [, jy, jm, jd] = match.map(Number);
  if (!isValidJalaaliDate(jy, jm, jd)) return null;
  return fromJalali({ jy, jm, jd });
};
