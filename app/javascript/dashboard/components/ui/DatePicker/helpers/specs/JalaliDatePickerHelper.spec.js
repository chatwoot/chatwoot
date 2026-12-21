import {
  addCalendarMonths,
  formatCalendarYearLabel,
  getCalendarMonthIndex,
  getCalendarWeekLabels,
  getCalendarYear,
  getWeeksForMonth,
  isJalaliCalendar,
  isSameCalendarMonth,
  monthName,
  moveCalendarDate,
  setCalendarMonth,
  setCalendarYear,
  startOfCalendarMonth,
  yearName,
} from '../DatePickerHelper';
import {
  formatJalaliInput,
  getJalaliParts,
} from 'shared/helpers/jalaliDateHelper';

const nowruz1405 = new Date(2026, 2, 21); // 1 Farvardin 1405

describe('Jalali calendar support in DatePickerHelper', () => {
  it('detects Persian locales', () => {
    expect(isJalaliCalendar('fa')).toBe(true);
    expect(isJalaliCalendar('fa-IR')).toBe(true);
    expect(isJalaliCalendar('en')).toBe(false);
  });

  it('formats Persian month, year and weekday labels', () => {
    expect(monthName(nowruz1405, 'fa')).toBe('فروردین');
    expect(yearName(nowruz1405, 'fa')).toBe('۱۴۰۵');
    expect(getCalendarWeekLabels('fa').map(day => day.label)).toEqual([
      'ش',
      'ی',
      'د',
      'س',
      'چ',
      'پ',
      'ج',
    ]);
    expect(formatCalendarYearLabel(1405, 'fa')).toBe('۱۴۰۵');
  });

  it('builds the Jalali month grid starting on Saturday', () => {
    const weeks = getWeeksForMonth(nowruz1405, undefined, 'fa');
    expect(weeks).toHaveLength(6);
    expect(weeks[0][0].getDay()).toBe(6);
    expect(formatJalaliInput(weeks[0][0])).toBe('۱۴۰۵/۰۱/۰۱');
    expect(weeks[5][6].getDay()).toBe(5); // ends on Friday
  });

  it('navigates and selects Jalali months and years', () => {
    const nextMonth = addCalendarMonths(nowruz1405, 1, 'fa');
    expect(getJalaliParts(nextMonth)).toEqual({ jy: 1405, jm: 2, jd: 1 });
    expect(startOfCalendarMonth(new Date(2026, 3, 25), 'fa')).toEqual(
      nextMonth
    );
    expect(isSameCalendarMonth(nextMonth, new Date(2026, 4, 10), 'fa')).toBe(
      true
    );
    expect(getCalendarMonthIndex(nextMonth, 'fa')).toBe(1);
    expect(getCalendarYear(nextMonth, 'fa')).toBe(1405);
    expect(getJalaliParts(setCalendarMonth(nextMonth, 11, 'fa'))).toEqual({
      jy: 1405,
      jm: 12,
      jd: 1,
    });
    expect(getJalaliParts(setCalendarYear(nextMonth, 1404, 'fa'))).toEqual({
      jy: 1404,
      jm: 2,
      jd: 1,
    });
  });

  it('moves the calendar by Jalali period', () => {
    const next = moveCalendarDate(
      'start',
      nowruz1405,
      new Date(2026, 3, 21),
      'next',
      'month',
      'fa'
    );
    expect(getJalaliParts(next.start)).toEqual({ jy: 1405, jm: 2, jd: 1 });

    const previous = moveCalendarDate(
      'start',
      nowruz1405,
      new Date(2026, 3, 21),
      'prev',
      'month',
      'fa'
    );
    expect(getJalaliParts(previous.start)).toEqual({
      jy: 1404,
      jm: 12,
      jd: 1,
    });
  });

  it('keeps Gregorian behavior for non-Persian locales', () => {
    expect(monthName(nowruz1405, 'en')).toBe('March');
    expect(yearName(nowruz1405, 'en')).toBe('2026');
    expect(getCalendarWeekLabels('en').map(day => day.label)).toEqual([
      'M',
      'T',
      'W',
      'T',
      'F',
      'S',
      'S',
    ]);
  });
});
