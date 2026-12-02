import { addDays, format, parseISO, startOfDay } from 'date-fns';

export const DATE_FIELDS = ['created_at', 'last_activity_at', 'resolved_at'];

export function dateSelection(bounds = {}) {
  const day = stamp => format(parseISO(stamp), 'yyyy-MM-dd');
  const previous = stamp => format(addDays(parseISO(stamp), -1), 'yyyy-MM-dd');
  if (bounds.gte && bounds.lt)
    return {
      mode: 'between',
      start: day(bounds.gte),
      end: previous(bounds.lt),
    };
  if (bounds.gte)
    return { mode: 'after', start: previous(bounds.gte), end: '' };
  if (bounds.lt) return { mode: 'before', start: day(bounds.lt), end: '' };
  return { mode: 'any', start: '', end: '' };
}

export function exportFilters(dates, choices) {
  const filters = {};
  Object.entries(choices).forEach(([key, values]) => {
    if (values.length) filters[key] = values.map(item => item.id);
  });
  const validDates = DATE_FIELDS.every(key => {
    const { mode, start, end } = dates[key];
    if (mode === 'any') return true;
    if (!start || (mode === 'between' && (!end || end < start))) return false;
    const day = startOfDay(parseISO(start));
    if (mode === 'before') filters[key] = { lt: day.toISOString() };
    if (mode === 'after') filters[key] = { gte: addDays(day, 1).toISOString() };
    if (mode === 'between')
      filters[key] = {
        gte: day.toISOString(),
        lt: addDays(startOfDay(parseISO(end)), 1).toISOString(),
      };
    return true;
  });
  return validDates ? filters : null;
}

export function reportExportFilters(report) {
  const filters = {};
  if (report.from && report.to)
    filters.created_at = {
      gte: new Date(report.from * 1000).toISOString(),
      lt: new Date((report.to + 1) * 1000).toISOString(),
    };
  const sources = {
    inboxes: 'inbox_ids',
    teams: 'team_ids',
    agents: 'assignee_ids',
    labels: 'label_ids',
  };
  Object.entries(sources).forEach(([source, key]) => {
    const items = [report[source]].flat().filter(Boolean);
    if (items.length) filters[key] = items.map(({ id }) => id);
  });
  return filters;
}
