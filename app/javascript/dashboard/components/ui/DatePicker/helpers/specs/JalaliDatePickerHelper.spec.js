import {
  addCalendarMonths,
  formatCalendarYearLabel,
  getCalendarMonthIndex,
  getCalendarWeekLabels,
  getActiveDateRange,
  getCalendarYear,
  getRangeAtOffset,
  getWeeksForMonth,
  getWeekStartsOn,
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

  it('uses Jalali month-to-date and Saturday weeks for Persian presets', () => {
    const april5 = new Date(2026, 3, 5, 12); // 16 Farvardin 1405
    const monthToDate = getActiveDateRange('monthToDate', april5, 'fa');

    expect(getJalaliParts(monthToDate.start)).toEqual({
      jy: 1405,
      jm: 1,
      jd: 1,
    });
    expect(monthToDate.start.getHours()).toBe(0);
    expect(monthToDate.end.getTime()).toBeGreaterThanOrEqual(april5.getTime());

    expect(getWeekStartsOn('fa')).toBe(6);
    const thisWeek = getActiveDateRange('thisWeek', april5, 'fa');
    expect(thisWeek.start.getDay()).toBe(6); // Saturday
    expect(getJalaliParts(thisWeek.start)).toEqual({
      jy: 1405,
      jm: 1,
      jd: 15,
    });
  });

  it('navigates Persian month and week ranges by calendar boundaries', () => {
    const april5 = new Date(2026, 3, 5, 12);
    const previousMonth = getRangeAtOffset('monthToDate', -1, april5, 'fa');

    expect(getJalaliParts(previousMonth.start)).toEqual({
      jy: 1404,
      jm: 12,
      jd: 1,
    });
    expect(getJalaliParts(previousMonth.end)).toEqual({
      jy: 1404,
      jm: 12,
      jd: 29,
    });

    const previousWeek = getRangeAtOffset('thisWeek', -1, april5, 'fa');
    expect(previousWeek.start.getDay()).toBe(6); // Saturday
    expect(previousWeek.end.getDay()).toBe(5); // Friday
    expect(getJalaliParts(previousWeek.start)).toEqual({
      jy: 1405,
      jm: 1,
      jd: 8,
    });
  });

  it('keeps Gregorian month-to-date for non-Persian locales', () => {
    const april5 = new Date(2026, 3, 5, 12);
    const monthToDate = getActiveDateRange('monthToDate', april5, 'en');
    expect(monthToDate.start).toEqual(new Date(2026, 3, 1, 0, 0, 0, 0));
    expect(getWeekStartsOn('en')).toBe(1);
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
