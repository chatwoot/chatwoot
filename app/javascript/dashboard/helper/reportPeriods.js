// The API only knows Gregorian weeks, months and years. For Persian it is told where the
// Solar Hijri ones start and end.
import { addDays, fromUnixTime, getUnixTime, startOfWeek } from 'date-fns';
import { formatTime as formatEnglishTime } from '@chatwoot/utils';
import { isPersian, localizeDigits } from 'shared/helpers/calendar';
import {
  addMonths,
  getMonth,
  startOfMonth,
  weekStartsOn,
} from './calendarMonths';

const PERSIAN_UNITS = { Day: 'روز', Hr: 'ساعت', Min: 'دقیقه', Sec: 'ثانیه' };

const PERIOD_ENDS = {
  week: date => addDays(startOfWeek(date, { weekStartsOn: weekStartsOn() }), 7),
  month: date => startOfMonth(addMonths(date, 1)),
  year: date => startOfMonth(addMonths(date, 12 - getMonth(date))),
};

// The end of the Solar Hijri period around a time, which the API cannot tell from its name.
export const periodEnd = (timestamp, period) =>
  isPersian() && PERIOD_ENDS[period]
    ? getUnixTime(PERIOD_ENDS[period](fromUnixTime(timestamp)))
    : undefined;

// The first period starts with the report, because the charts leave out what is before it.
export const periodStarts = ({ groupBy, from, to }) => {
  if (!periodEnd(from, groupBy)) return undefined;

  const starts = [];
  for (let start = from; start < to; start = periodEnd(start, groupBy)) {
    starts.push(start);
  }
  return starts.join(',');
};

// "3 Hr 56 Min", and «۳ ساعت ۵۶ دقیقه» for Persian.
export const formatTime = seconds => {
  const time = formatEnglishTime(seconds);
  return isPersian()
    ? localizeDigits(time).replace(/[a-z]+/gi, unit => PERSIAN_UNITS[unit])
    : time;
};
