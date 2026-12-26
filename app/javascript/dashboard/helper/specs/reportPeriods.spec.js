import { ref } from 'vue';
import { setCalendarLocale } from 'shared/helpers/calendar';
import { formatTime, periodEnd, periodStarts } from '../reportPeriods';

const locale = ref('en');
const unix = (...date) => new Date(...date).getTime() / 1000;

describe('reportPeriods', () => {
  beforeEach(() => {
    locale.value = 'fa';
    setCalendarLocale(locale);
  });

  afterEach(() => {
    locale.value = 'en';
  });

  it.each([
    // Friday 4 and Saturday 5 Dey 1405
    ['week', [2026, 11, 25], [2026, 11, 26], [2026, 11, 19]],
    // 30 Azar and 1 Dey 1405
    ['month', [2026, 11, 21], [2026, 11, 22], [2026, 10, 22]],
    // 29 Esfand 1404 and 1 Farvardin 1405
    ['year', [2026, 2, 20], [2026, 2, 21], [2025, 2, 21]],
  ])('starts a new %s on the right day', (groupBy, last, first, start) => {
    const from = unix(...last);
    const to = unix(...first);
    expect(periodStarts({ groupBy, from, to })).toBe(`${from}`);
    expect(periodStarts({ groupBy, from, to: to + 1 })).toBe(`${from},${to}`);
    expect(periodEnd(from, groupBy)).toBe(to);
    expect(periodEnd(unix(...start), groupBy)).toBe(to);
  });

  it('ends a leap year after 366 days', () => {
    expect(periodEnd(unix(2024, 2, 20), 'year')).toBe(unix(2025, 2, 21));
  });

  it.each([
    [0, '۰ ثانیه', '0 Sec'],
    [128, '۲ دقیقه ۸ ثانیه', '2 Min 8 Sec'],
    [14160, '۳ ساعت ۵۶ دقیقه', '3 Hr 56 Min'],
    [180000, '۲ روز ۲ ساعت', '2 Day 2 Hr'],
  ])('writes %i seconds in the language of the reports', (time, fa, en) => {
    expect(formatTime(time)).toBe(fa);
    locale.value = 'ar';
    expect(formatTime(time)).toBe(en);
  });

  it('leaves days and every other language to the API', () => {
    const from = unix(2026, 11, 25);
    const to = unix(2026, 11, 26);
    expect(periodStarts({ groupBy: 'day', from, to })).toBeUndefined();
    expect(periodEnd(from, 'day')).toBeUndefined();
    locale.value = 'en';
    expect(periodStarts({ groupBy: 'month', from, to })).toBeUndefined();
    expect(periodEnd(from, 'month')).toBeUndefined();
  });
});
