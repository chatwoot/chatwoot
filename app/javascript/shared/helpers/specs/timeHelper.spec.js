import {
  dateFormat,
  dynamicTime,
  getDayDifferenceFromNow,
  hasOneDayPassed,
  messageStamp,
  messageTimestamp,
  relativeDayTimestamp,
  shortTimestamp,
} from 'shared/helpers/timeHelper';

beforeEach(() => {
  process.env.TZ = 'UTC';
  vi.useFakeTimers('modern');
  const mockDate = new Date(Date.UTC(2023, 4, 5));
  vi.setSystemTime(mockDate);
});

afterEach(() => {
  vi.useRealTimers();
});

describe('#messageStamp', () => {
  it('returns correct value', () => {
    expect(messageStamp(1612971343)).toEqual('3:35 PM');
    expect(messageStamp(1612971343, 'LLL d, h:mm a')).toEqual(
      'Feb 10, 3:35 PM'
    );
  });
});

describe('#messageTimestamp', () => {
  it('should return the message date in the specified format if the message was sent in the current year', () => {
    expect(messageTimestamp(1680777464)).toEqual('Apr 6, 2023');
  });
  it('should return the message date and time in a different format if the message was sent in a different year', () => {
    expect(messageTimestamp(1612971343)).toEqual('Feb 10 2021, 3:35 PM');
  });
});

describe('#relativeDayTimestamp', () => {
  // System time is mocked to May 5, 2023 00:00 UTC.
  const toUnix = date => Math.floor(date / 1000);

  it('returns the time for timestamps from today', () => {
    const today = toUnix(Date.UTC(2023, 4, 5, 15, 35, 0));
    expect(relativeDayTimestamp(today, 'Yesterday')).toEqual('3:35 PM');
  });

  it('returns the supplied label for timestamps from yesterday', () => {
    const yesterday = toUnix(Date.UTC(2023, 4, 4, 9, 0, 0));
    expect(relativeDayTimestamp(yesterday, 'Yesterday')).toEqual('Yesterday');
  });

  it('returns a day and month for older timestamps in the current year', () => {
    const earlierThisYear = toUnix(Date.UTC(2023, 1, 10, 12, 0, 0));
    expect(relativeDayTimestamp(earlierThisYear, 'Yesterday')).toEqual(
      'Feb 10'
    );
  });

  it('returns a full date for timestamps from a previous year', () => {
    const lastYear = toUnix(Date.UTC(2021, 1, 10, 12, 0, 0));
    expect(relativeDayTimestamp(lastYear, 'Yesterday')).toEqual('Feb 10, 2021');
  });
});

describe('#dynamicTime', () => {
  it('returns correct value', () => {
    Date.now = vi.fn(() => new Date(Date.UTC(2023, 1, 14)).valueOf());
    expect(dynamicTime(1612971343)).toEqual('about 2 years ago');
  });
});

describe('#dateFormat', () => {
  it('returns correct value', () => {
    expect(dateFormat(1612971343)).toEqual('Feb 10, 2021');
    expect(dateFormat(1612971343, 'LLL d, yyyy')).toEqual('Feb 10, 2021');
  });
});

describe('#shortTimestamp', () => {
  // Test cases when withAgo is false or not provided
  it('returns correct value without ago', () => {
    expect(shortTimestamp('in less than a minute')).toEqual('now');
    expect(shortTimestamp('less than a minute ago')).toEqual('now');
    expect(shortTimestamp('1 minute ago')).toEqual('1m');
    expect(shortTimestamp('12 minutes ago')).toEqual('12m');
    expect(shortTimestamp('a minute ago')).toEqual('1m');
    expect(shortTimestamp('an hour ago')).toEqual('1h');
    expect(shortTimestamp('1 hour ago')).toEqual('1h');
    expect(shortTimestamp('2 hours ago')).toEqual('2h');
    expect(shortTimestamp('1 day ago')).toEqual('1d');
    expect(shortTimestamp('a day ago')).toEqual('1d');
    expect(shortTimestamp('3 days ago')).toEqual('3d');
    expect(shortTimestamp('a month ago')).toEqual('1mo');
    expect(shortTimestamp('1 month ago')).toEqual('1mo');
    expect(shortTimestamp('2 months ago')).toEqual('2mo');
    expect(shortTimestamp('a year ago')).toEqual('1y');
    expect(shortTimestamp('1 year ago')).toEqual('1y');
    expect(shortTimestamp('4 years ago')).toEqual('4y');
  });

  // Test cases when withAgo is true
  it('returns correct value with ago', () => {
    expect(shortTimestamp('less than a minute ago', true)).toEqual('now');
    expect(shortTimestamp('1 minute ago', true)).toEqual('1m ago');
    expect(shortTimestamp('12 minutes ago', true)).toEqual('12m ago');
    expect(shortTimestamp('a minute ago', true)).toEqual('1m ago');
    expect(shortTimestamp('an hour ago', true)).toEqual('1h ago');
    expect(shortTimestamp('1 hour ago', true)).toEqual('1h ago');
    expect(shortTimestamp('2 hours ago', true)).toEqual('2h ago');
    expect(shortTimestamp('1 day ago', true)).toEqual('1d ago');
    expect(shortTimestamp('a day ago', true)).toEqual('1d ago');
    expect(shortTimestamp('3 days ago', true)).toEqual('3d ago');
    expect(shortTimestamp('a month ago', true)).toEqual('1mo ago');
    expect(shortTimestamp('1 month ago', true)).toEqual('1mo ago');
    expect(shortTimestamp('2 months ago', true)).toEqual('2mo ago');
    expect(shortTimestamp('a year ago', true)).toEqual('1y ago');
    expect(shortTimestamp('1 year ago', true)).toEqual('1y ago');
    expect(shortTimestamp('4 years ago', true)).toEqual('4y ago');
  });
});

describe('#getDayDifferenceFromNow', () => {
  it('returns 0 for timestamps from today', () => {
    // Mock current date: May 5, 2023
    const now = new Date(Date.UTC(2023, 4, 5, 12, 0, 0)); // 12:00 PM
    const todayTimestamp = Math.floor(now.getTime() / 1000); // Same day

    expect(getDayDifferenceFromNow(now, todayTimestamp)).toEqual(0);
  });

  it('returns 2 for timestamps from 2 days ago', () => {
    const now = new Date(Date.UTC(2023, 4, 5, 12, 0, 0)); // May 5, 2023
    const twoDaysAgoTimestamp = Math.floor(
      new Date(Date.UTC(2023, 4, 3, 10, 0, 0)).getTime() / 1000
    ); // May 3, 2023

    expect(getDayDifferenceFromNow(now, twoDaysAgoTimestamp)).toEqual(2);
  });

  it('returns 7 for timestamps from a week ago', () => {
    const now = new Date(Date.UTC(2023, 4, 5, 12, 0, 0)); // May 5, 2023
    const weekAgoTimestamp = Math.floor(
      new Date(Date.UTC(2023, 3, 28, 8, 0, 0)).getTime() / 1000
    ); // April 28, 2023

    expect(getDayDifferenceFromNow(now, weekAgoTimestamp)).toEqual(7);
  });

  it('returns 30 for timestamps from a month ago', () => {
    const now = new Date(Date.UTC(2023, 4, 5, 12, 0, 0)); // May 5, 2023
    const monthAgoTimestamp = Math.floor(
      new Date(Date.UTC(2023, 3, 5, 12, 0, 0)).getTime() / 1000
    ); // April 5, 2023

    expect(getDayDifferenceFromNow(now, monthAgoTimestamp)).toEqual(30);
  });

  it('handles edge case with different times on same day', () => {
    const now = new Date(Date.UTC(2023, 4, 5, 23, 59, 59)); // May 5, 2023 11:59:59 PM
    const morningTimestamp = Math.floor(
      new Date(Date.UTC(2023, 4, 5, 0, 0, 1)).getTime() / 1000
    ); // May 5, 2023 12:00:01 AM

    expect(getDayDifferenceFromNow(now, morningTimestamp)).toEqual(0);
  });

  it('handles cross-month boundaries correctly', () => {
    const now = new Date(Date.UTC(2023, 4, 1, 12, 0, 0)); // May 1, 2023
    const lastMonthTimestamp = Math.floor(
      new Date(Date.UTC(2023, 3, 30, 12, 0, 0)).getTime() / 1000
    ); // April 30, 2023

    expect(getDayDifferenceFromNow(now, lastMonthTimestamp)).toEqual(1);
  });

  it('handles cross-year boundaries correctly', () => {
    const now = new Date(Date.UTC(2023, 0, 2, 12, 0, 0)); // January 2, 2023
    const lastYearTimestamp = Math.floor(
      new Date(Date.UTC(2022, 11, 31, 12, 0, 0)).getTime() / 1000
    ); // December 31, 2022

    expect(getDayDifferenceFromNow(now, lastYearTimestamp)).toEqual(2);
  });
});

describe('#hasOneDayPassed', () => {
  beforeEach(() => {
    // Mock current date: May 5, 2023, 12:00 PM UTC (1683288000)
    const mockDate = new Date(1683288000 * 1000);
    vi.setSystemTime(mockDate);
  });

  it('returns false for timestamps from today', () => {
    // Same day, different time - May 5, 2023 8:00 AM UTC
    const todayTimestamp = 1683273600;

    expect(hasOneDayPassed(todayTimestamp)).toBe(false);
  });

  it('returns false for timestamps from yesterday (less than 24 hours)', () => {
    // Yesterday but less than 24 hours ago - May 4, 2023 6:00 PM UTC (18 hours ago)
    const yesterdayTimestamp = 1683230400;

    expect(hasOneDayPassed(yesterdayTimestamp)).toBe(false);
  });

  it('returns true for timestamps from exactly 1 day ago', () => {
    // Exactly 24 hours ago - May 4, 2023 12:00 PM UTC
    const oneDayAgoTimestamp = 1683201600;

    expect(hasOneDayPassed(oneDayAgoTimestamp)).toBe(true);
  });

  it('returns true for timestamps from more than 1 day ago', () => {
    // 2 days ago - May 3, 2023 10:00 AM UTC
    const twoDaysAgoTimestamp = 1683108000;

    expect(hasOneDayPassed(twoDaysAgoTimestamp)).toBe(true);
  });

  it('returns true for timestamps from a week ago', () => {
    // 7 days ago - April 28, 2023 8:00 AM UTC
    const weekAgoTimestamp = 1682668800;

    expect(hasOneDayPassed(weekAgoTimestamp)).toBe(true);
  });

  it('returns true for null timestamp (defensive check)', () => {
    expect(hasOneDayPassed(null)).toBe(true);
  });

  it('returns true for undefined timestamp (defensive check)', () => {
    expect(hasOneDayPassed(undefined)).toBe(true);
  });

  it('returns true for zero timestamp (defensive check)', () => {
    expect(hasOneDayPassed(0)).toBe(true);
  });

  it('returns true for empty string timestamp (defensive check)', () => {
    expect(hasOneDayPassed('')).toBe(true);
  });

  it('handles cross-month boundaries correctly', () => {
    // Set current time to May 1, 2023 12:00 PM UTC (1682942400)
    const mayFirst = new Date(1682942400 * 1000);
    vi.setSystemTime(mayFirst);

    // April 29, 2023 12:00 PM UTC (1682769600) - 2 days ago, crossing month boundary
    const crossMonthTimestamp = 1682769600;

    expect(hasOneDayPassed(crossMonthTimestamp)).toBe(true);
  });

  it('handles cross-year boundaries correctly', () => {
    // Set current time to January 2, 2023 12:00 PM UTC (1672660800)
    const newYear = new Date(1672660800 * 1000);
    vi.setSystemTime(newYear);

    // December 30, 2022 12:00 PM UTC (1672401600) - 3 days ago, crossing year boundary
    const crossYearTimestamp = 1672401600;

    expect(hasOneDayPassed(crossYearTimestamp)).toBe(true);
  });
});

describe('Persian locale formatting', () => {
  beforeEach(() => {
    document.documentElement.lang = 'fa';
  });

  afterEach(() => {
    document.documentElement.lang = 'en';
  });

  it('formats message time with the Persian 24-hour clock and digits', () => {
    expect(messageStamp(1612971343)).toEqual('۱۵:۳۵');
    expect(messageStamp(1612971343, 'LLL d yyyy, h:mm a')).toEqual(
      '۲۲ بهمن ۱۳۹۹ ساعت ۱۵:۳۵'
    );
  });

  it('formats timestamps with the Jalali calendar', () => {
    expect(messageTimestamp(1612971343)).toEqual('۲۲ بهمن ۱۳۹۹');
    expect(dateFormat(1612971343)).toEqual('۲۲ بهمن ۱۳۹۹');
    expect(dateFormat(1612971343, 'LLL d, yyyy')).toEqual('۲۲ بهمن ۱۳۹۹');
  });

  it('keeps requested time fields in Persian timestamps', () => {
    // Another Jalali year: the requested time is kept and the year is added.
    expect(messageTimestamp(1612971343, 'LLL d, h:mm a')).toEqual(
      '۲۲ بهمن ۱۳۹۹ ساعت ۱۵:۳۵'
    );

    // Same Jalali year (1402): date plus the requested time, without the year.
    expect(messageTimestamp(1680777464, 'LLL d, h:mm a')).toEqual(
      '۱۷ فروردین ساعت ۱۰:۳۷'
    );
    expect(messageTimestamp(1680777464)).toEqual('۱۷ فروردین ۱۴۰۲');
  });

  it('formats relative day timestamps in Persian', () => {
    const toUnix = date => Math.floor(date / 1000);
    const today = toUnix(Date.UTC(2023, 4, 5, 15, 35, 0));
    const yesterday = toUnix(Date.UTC(2023, 4, 4, 9, 0, 0));
    const earlierThisYear = toUnix(Date.UTC(2023, 1, 10, 12, 0, 0));
    const lastYear = toUnix(Date.UTC(2021, 1, 10, 12, 0, 0));

    expect(relativeDayTimestamp(today, 'دیروز')).toEqual('۱۵:۳۵');
    expect(relativeDayTimestamp(yesterday, 'دیروز')).toEqual('دیروز');
    expect(relativeDayTimestamp(earlierThisYear, 'دیروز')).toEqual(
      '۲۱ بهمن ۱۴۰۱'
    );
    expect(relativeDayTimestamp(lastYear, 'دیروز')).toEqual('۲۲ بهمن ۱۳۹۹');
  });

  it('formats relative time and short timestamps in Persian', () => {
    Date.now = vi.fn(() => new Date(Date.UTC(2023, 1, 14)).valueOf());
    expect(dynamicTime(1612971343)).toEqual('حدود ۲ سال قبل');
    expect(shortTimestamp('کمتر از یک دقیقه پیش')).toEqual('اکنون');
    expect(shortTimestamp('حدود ۳ روز پیش')).toEqual('۳ روز');
    expect(shortTimestamp('۳ ساعت پیش', true)).toEqual('۳ ساعت پیش');
  });
});
