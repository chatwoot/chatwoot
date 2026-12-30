import { ref } from 'vue';
import { formatDistanceStrict } from 'date-fns';
import {
  calendarLocale,
  distanceLocale,
  format,
  isPersian,
  isSameYear,
  localizeDigits,
  separateDate,
  setCalendarLocale,
} from '../calendar';
import {
  dynamicTime,
  messageTimestamp,
  relativeDayTimestamp,
  shortTimestamp,
} from '../timeHelper';
import { formatDate } from '../DateHelper';

const locale = ref('en');
// 1 Farvardin 1404
const NOWRUZ = new Date(2025, 2, 21, 14, 5);
const toUnix = date => date.getTime() / 1000;

describe('calendar', () => {
  beforeEach(() => {
    locale.value = 'fa';
    setCalendarLocale(locale);
  });

  afterEach(() => {
    locale.value = 'en';
    vi.useRealTimers();
  });

  it.each([
    ['MMM d, yyyy', '۱ فروردین ۱۴۰۴'],
    ['LLL d, h:mm a', '۱ فروردین، ۱۴:۰۵'],
    ['EEEE, MMM d', 'جمعه ۱ فروردین'],
    ['EEE, d MMM yyyy', 'جمعه ۱ فروردین ۱۴۰۴'],
    ['dd-MMM', '۱ فروردین'],
    ['MMMM yyyy', 'فروردین ۱۴۰۴'],
    ['yyyy', '۱۴۰۴'],
    ['h:mm a', '۱۴:۰۵'],
  ])(
    'shows %s in the Solar Hijri calendar for Persian',
    (pattern, expected) => {
      expect(format(NOWRUZ, pattern)).toBe(expected);
    }
  );

  it('writes Tuesday with a zero-width non-joiner', () => {
    expect(format(new Date(2025, 2, 25), 'EEEE')).toBe('سه\u200cشنبه');
  });

  it('makes no formatter until a Persian date is shown', async () => {
    const { DateTimeFormat } = Intl;
    const created = [];
    Intl.DateTimeFormat = class extends DateTimeFormat {
      constructor(...args) {
        super(...args);
        created.push(args[0]);
      }
    };
    vi.resetModules();
    const calendar = await import('../calendar');
    calendar.format(NOWRUZ, 'MMM d, yyyy');
    calendar.isSameYear(NOWRUZ, NOWRUZ);
    expect(created).toEqual([]);

    calendar.setCalendarLocale(locale);
    calendar.format(NOWRUZ, 'MMM d, yyyy');
    calendar.format(NOWRUZ, 'h:mm a');
    expect(created).toEqual(['fa-IR']);
    Intl.DateTimeFormat = DateTimeFormat;
  });

  it('leaves every other language as date-fns formats it', () => {
    locale.value = 'ar';
    expect(isPersian()).toBe(false);
    expect(calendarLocale()).toBeUndefined();
    expect(format(NOWRUZ, 'MMM d, yyyy h:mm a')).toBe('Mar 21, 2025 2:05 PM');
  });

  it('compares years in the calendar of the language', () => {
    const esfand = new Date(2025, 2, 20);
    expect(isSameYear(esfand, NOWRUZ)).toBe(false);
    locale.value = 'en';
    expect(isSameYear(esfand, NOWRUZ)).toBe(true);
  });

  it('adds the year to a message from the previous Solar Hijri year', () => {
    vi.useFakeTimers().setSystemTime(new Date(2025, 5, 1));
    const lastYear = toUnix(new Date(2025, 2, 20, 9, 30));
    const thisYear = toUnix(NOWRUZ);

    expect(messageTimestamp(lastYear, 'LLL d, h:mm a')).toBe(
      '۳۰ اسفند ۱۴۰۳، ۹:۳۰'
    );
    expect(messageTimestamp(thisYear, 'LLL d, h:mm a')).toBe(
      '۱ فروردین، ۱۴:۰۵'
    );
    expect(relativeDayTimestamp(lastYear, 'دیروز')).toBe('۳۰ اسفند ۱۴۰۳');
    expect(relativeDayTimestamp(thisYear, 'دیروز')).toBe('۱ فروردین');
  });

  it.each([
    ['2025-06-01T11:59:50Z', 'اکنون', 'اکنون'],
    ['2025-06-01T11:55:00Z', '۵ دقیقه پیش', '۵ دقیقه'],
    ['2025-06-01T09:00:00Z', '۳ ساعت پیش', '۳ ساعت'],
    ['2025-05-31T11:00:00Z', '۱ روز پیش', '۱ روز'],
    ['2025-03-25T12:00:00Z', '۲ ماه پیش', '۲ ماه'],
    ['2022-09-01T12:00:00Z', '۳ سال پیش', '۳ سال'],
    ['2025-06-06T12:00:00Z', '۵ روز دیگر', '۵ روز'],
  ])('shows how far %s is in Persian', (time, distance, short) => {
    vi.useFakeTimers().setSystemTime(new Date('2025-06-01T12:00:00Z'));
    const relative = dynamicTime(toUnix(new Date(time)));

    expect(relative).toBe(distance);
    expect(shortTimestamp(relative)).toBe(short);
    expect(shortTimestamp(relative, true)).toBe(distance);
  });

  it('keeps a date in order after a text that is not translated yet', () => {
    expect(separateDate('Created ۱۲ روز پیش')).toBe('Created \u200f۱۲ روز پیش');
    expect(separateDate('John · 5 (۴ دی ۱۴۰۵)')).toBe(
      'John · 5 (\u200f۴ دی ۱۴۰۵)'
    );
    const nodes = ['Created ', '۴ دی'];
    ['ایجاد شده در ۴ دی', 'Showing ۱ - ۴ of ۴ items', nodes].forEach(text =>
      expect(separateDate(text)).toBe(text)
    );
    locale.value = 'ur';
    expect(separateDate('Created ۱۲ روز')).toBe('Created ۱۲ روز');
  });

  it('writes digits in Persian only for Persian', () => {
    expect(localizeDigits(1405)).toBe('۱۴۰۵');
    locale.value = 'ar';
    expect(localizeDigits(1405)).toBe(1405);
  });

  it('writes a duration in the language of the dashboard', () => {
    const end = new Date(2025, 2, 21, 14, 17);
    const duration = () =>
      formatDistanceStrict(NOWRUZ, end, { locale: distanceLocale() });

    expect(duration()).toBe('۱۲ دقیقه');
    locale.value = 'ar';
    expect(duration()).toBe('12 minutes');
  });

  it('shows the date separator of the widget in the Solar Hijri calendar', () => {
    const texts = { todayText: 'امروز', yesterdayText: 'دیروز' };
    expect(formatDate({ date: 'Mar 21, 2025', ...texts })).toBe(
      '۱ فروردین ۱۴۰۴'
    );
  });
});
