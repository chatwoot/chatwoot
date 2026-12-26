// The API only knows Gregorian weeks, months and years. For Persian it is told where the
// Solar Hijri ones start and end.
import { addDays, fromUnixTime, getUnixTime, startOfWeek } from 'date-fns';
import { formatTime as formatEnglishTime } from '@chatwoot/utils';
import { isPersian, localizeDigits } from 'shared/helpers/calendar';
import {
  addMonths,
  addYears,
  getMonth,
  startOfMonth,
  subMonths,
  weekStartsOn,
} from './calendarMonths';

const PERSIAN_UNITS = { Day: 'روز', Hr: 'ساعت', Min: 'دقیقه', Sec: 'ثانیه' };

const PERIODS = {
  week: {
    startOf: date => startOfWeek(date, { weekStartsOn: weekStartsOn() }),
    next: start => addDays(start, 7),
  },
  month: { startOf: startOfMonth, next: start => addMonths(start, 1) },
  year: {
    startOf: date => startOfMonth(subMonths(date, getMonth(date))),
    next: start => addYears(start, 1),
  },
};

const persianPeriod = period => (isPersian() ? PERIODS[period] : undefined);

// The starts of the Solar Hijri periods of a report, the first of which may be before it.
export const periodStarts = ({ groupBy, from, to }) => {
  const period = persianPeriod(groupBy);
  if (!period) return undefined;

  const starts = [];
  let start = period.startOf(fromUnixTime(from));
  while (getUnixTime(start) < to) {
    starts.push(getUnixTime(start));
    start = period.next(start);
  }
  return starts.join(',');
};

// The end of a Solar Hijri bar, which the API cannot tell from the period's name.
export const periodEnd = (timestamp, period) =>
  persianPeriod(period) &&
  getUnixTime(persianPeriod(period).next(fromUnixTime(timestamp)));

// "3 Hr 56 Min", and «۳ ساعت ۵۶ دقیقه» for Persian.
export const formatTime = seconds => {
  const time = formatEnglishTime(seconds);
  return isPersian()
    ? localizeDigits(time).replace(/[a-z]+/gi, unit => PERSIAN_UNITS[unit])
    : time;
};
