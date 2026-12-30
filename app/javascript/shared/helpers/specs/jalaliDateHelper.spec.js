import {
  addJalaliMonths,
  formatJalaliInput,
  fromJalali,
  getJalaliMonthGrid,
  getJalaliParts,
  getJalaliWeekNumber,
  isSameJalaliMonth,
  parseJalaliInput,
  startOfJalaliMonth,
} from '../jalaliDateHelper';

describe('jalaliDateHelper', () => {
  // 21 March 2026 is 1 Farvardin 1405.
  const nowruz = new Date(2026, 2, 21);

  it('converts Gregorian dates to Jalali', () => {
    expect(getJalaliParts(nowruz)).toEqual({ jy: 1405, jm: 1, jd: 1 });
    expect(fromJalali({ jy: 1405, jm: 1, jd: 1 })).toEqual(nowruz);
  });

  it('navigates by Jalali months across year boundaries', () => {
    const esfand = new Date(2026, 1, 20); // 1 Esfand 1404
    expect(getJalaliParts(esfand)).toEqual({ jy: 1404, jm: 12, jd: 1 });
    expect(getJalaliParts(addJalaliMonths(esfand, 1))).toEqual({
      jy: 1405,
      jm: 1,
      jd: 1,
    });
    expect(getJalaliParts(addJalaliMonths(esfand, -1))).toEqual({
      jy: 1404,
      jm: 11,
      jd: 1,
    });
  });

  it('starts and compares Jalali months', () => {
    const midMonth = new Date(2026, 2, 31);
    expect(startOfJalaliMonth(midMonth)).toEqual(nowruz);
    expect(isSameJalaliMonth(midMonth, nowruz)).toBe(true);
    expect(isSameJalaliMonth(midMonth, new Date(2026, 3, 20))).toBe(true);
    expect(isSameJalaliMonth(midMonth, new Date(2026, 3, 21))).toBe(false);
  });

  it('builds a six-week grid that starts on Saturday', () => {
    const grid = getJalaliMonthGrid(nowruz);
    expect(grid).toHaveLength(6);
    expect(grid.every(week => week.length === 7)).toBe(true);
    // 1 Farvardin 1405 is Saturday 21 March 2026.
    expect(grid[0][0].getDay()).toBe(6);
    expect(formatJalaliInput(grid[0][0])).toBe('۱۴۰۵/۰۱/۰۱');
  });

  it('formats and parses Jalali date input with Persian or Latin digits', () => {
    expect(formatJalaliInput(nowruz)).toBe('۱۴۰۵/۰۱/۰۱');
    expect(parseJalaliInput('۱۴۰۵/۰۱/۰۱')).toEqual(nowruz);
    expect(parseJalaliInput('1405/1/1')).toEqual(nowruz);
    expect(parseJalaliInput('1405/12/30')).toBeNull(); // 1405 is not a leap year
  });

  it('computes weeks within a Jalali year', () => {
    expect(getJalaliWeekNumber(nowruz)).toBe(1);
    expect(getJalaliWeekNumber(new Date(2026, 2, 27))).toBe(1);
    expect(getJalaliWeekNumber(new Date(2026, 2, 28))).toBe(2);
  });
});
