import { ref } from 'vue';
import { format } from 'date-fns';
import { setCalendarLocale } from 'shared/helpers/calendar';
import {
  addMonths,
  addYears,
  differenceInCalendarMonths,
  endOfMonth,
  formatNumericDate,
  getDate,
  getMonth,
  getWeek,
  getYear,
  isSameMonth,
  parsePersianDate,
  setMonth,
  setYear,
  startOfMonth,
} from '../calendarMonths';

const locale = ref('en');
const numeric = date => [getYear(date), getMonth(date) + 1, getDate(date)];
const iso = date => format(date, 'yyyy-MM-dd');

describe('calendarMonths', () => {
  beforeEach(() => {
    locale.value = 'fa';
    setCalendarLocale(locale);
  });

  afterEach(() => {
    locale.value = 'en';
  });

  // Official first days of the year; 1399, 1403 and 1408 are leap years, 1404 and 1407 are not.
  it.each([
    ['2020-03-20', 1399],
    ['2021-03-21', 1400],
    ['2024-03-20', 1403],
    ['2025-03-21', 1404],
    ['2026-03-21', 1405],
    ['2028-03-20', 1407],
    ['2029-03-20', 1408],
    ['2030-03-21', 1409],
  ])('starts the year of %s in %i', (day, year) => {
    expect(numeric(new Date(`${day}T12:00:00`))).toEqual([year, 1, 1]);
    expect(iso(parsePersianDate(`${year}/1/1`))).toBe(day);
  });

  it('writes a numeric date in the calendar of the language', () => {
    const day = new Date(2026, 11, 25);
    expect(formatNumericDate(day)).toBe('۱۴۰۵/۱۰/۰۴');
    expect(formatNumericDate(new Date('n/a'))).toBe('Invalid Date');

    locale.value = 'en';
    expect(formatNumericDate(day)).toBe(day.toLocaleDateString());
  });

  it('reads back every day it writes', () => {
    const day = new Date(2019, 2, 1);
    while (day.getFullYear() < 2031) {
      expect(iso(parsePersianDate(formatNumericDate(day)))).toBe(iso(day));
      day.setDate(day.getDate() + 1);
    }
  });

  it.each([
    ['1404/06/31', 1, '1404/07/30'],
    ['1404/01/31', 6, '1404/07/30'],
    ['1403/12/30', 12, '1404/12/29'],
    ['1404/01/01', -1, '1403/12/01'],
    ['1405/10/04', -120, '1395/10/04'],
  ])('keeps the day inside the month: %s and %i months', (from, months, to) => {
    expect(iso(addMonths(parsePersianDate(from), months))).toBe(
      iso(parsePersianDate(to))
    );
  });

  it('moves by Solar Hijri months and years', () => {
    const day = new Date(2026, 11, 25, 14, 30); // 4 Dey 1405
    expect(iso(startOfMonth(day))).toBe('2026-12-22');
    expect(iso(endOfMonth(day))).toBe('2027-01-20');
    expect(numeric(setMonth(day, 0))).toEqual([1405, 1, 4]);
    expect(numeric(setYear(day, 1400))).toEqual([1400, 10, 4]);
    expect(numeric(addYears(day, 1))).toEqual([1406, 10, 4]);
    expect(addMonths(day, 1).getHours()).toBe(14);
    expect(isSameMonth(day, new Date(2027, 0, 20))).toBe(true);
    expect(isSameMonth(day, new Date(2026, 11, 21))).toBe(false);
    expect(differenceInCalendarMonths(day, new Date(2025, 2, 21))).toBe(21);
  });

  it('counts weeks from the Saturday of the week that holds 1 Farvardin', () => {
    expect(getWeek(new Date(2026, 2, 21))).toBe(1); // Saturday, 1 Farvardin 1405
    expect(getWeek(new Date(2026, 2, 28))).toBe(2);
    expect(getWeek(new Date(2025, 2, 15))).toBe(1); // 1404 starts on that Friday
  });

  it('accepts Persian, Arabic and Latin digits with any separator', () => {
    ['۱۴۰۴/۰۱/۱۵', '١٤٠٤-١-١٥', '1404.1.15', ' 1404 01 15 '].forEach(text => {
      expect(iso(parsePersianDate(text))).toBe('2025-04-04');
    });
  });

  it('reads the name of a month, with or without the year', () => {
    ['۴ دی ۱۴۰۵', '4 دي 1405'].forEach(text => {
      expect(iso(parsePersianDate(text))).toBe('2026-12-25');
    });
    expect(iso(parsePersianDate('۴ دی', 1406))).toBe('2027-12-25');
  });

  it('refuses dates that do not exist', () => {
    [
      '1404/12/30',
      '1404/07/31',
      '1404/13/01',
      '1404/00/10',
      '1404/01/00',
      '04/01/15',
      '1404/01',
      '1404/01/01/01',
      '2026-12-25',
      '31 دی',
      '4 دی 1405 10',
      'فردا',
      '',
    ].forEach(text => {
      expect(parsePersianDate(text).getTime()).toBeNaN();
    });
  });

  it('stays Gregorian for every other language', () => {
    locale.value = 'en';
    const day = new Date(2026, 11, 25);
    expect(numeric(day)).toEqual([2026, 12, 25]);
    expect(iso(startOfMonth(day))).toBe('2026-12-01');
    expect(iso(addMonths(new Date(2026, 0, 31), 1))).toBe('2026-02-28');
    expect(iso(setYear(day, 2020))).toBe('2020-12-25');
  });
});
