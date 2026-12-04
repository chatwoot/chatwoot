import { addDays, format, parseISO, startOfDay } from 'date-fns';
import {
  DATE_RANGE_TYPES,
  getActiveDateRange,
} from 'dashboard/components/ui/DatePicker/helpers/DatePickerHelper';

const DATE_FORMAT = 'yyyy-MM-dd';

export const DATE_PRESETS = [
  DATE_RANGE_TYPES.LAST_7_DAYS,
  DATE_RANGE_TYPES.LAST_30_DAYS,
  DATE_RANGE_TYPES.LAST_3_MONTHS,
  DATE_RANGE_TYPES.LAST_6_MONTHS,
  DATE_RANGE_TYPES.LAST_YEAR,
];

export function presetSelection(mode) {
  const { start, end } = getActiveDateRange(mode, new Date());
  return {
    mode,
    start: format(start, DATE_FORMAT),
    end: format(end, DATE_FORMAT),
  };
}

export function dateSelection(bounds = {}) {
  const day = stamp => format(parseISO(stamp), DATE_FORMAT);
  const previous = stamp => format(addDays(parseISO(stamp), -1), DATE_FORMAT);
  if (bounds.gte && bounds.lt) {
    const start = day(bounds.gte);
    const end = previous(bounds.lt);
    const preset = DATE_PRESETS.map(presetSelection).find(
      range => range.start === start && range.end === end
    );
    return preset || { mode: 'between', start, end };
  }
  if (bounds.gte)
    return { mode: 'after', start: previous(bounds.gte), end: '' };
  if (bounds.lt) return { mode: 'before', start: day(bounds.lt), end: '' };
  return presetSelection(DATE_RANGE_TYPES.LAST_7_DAYS);
}

// A missing field is unrestricted. A visible, unfinished row must be completed
// or removed before the preview and export can run.
export function initialFilterDraft(filters, options) {
  const draft = {};
  if (filters.created_at) draft.created_at = dateSelection(filters.created_at);
  Object.keys(options).forEach(key => {
    if (!filters[key]?.length) return;
    draft[key] = filters[key].map(id => ({ id, name: String(id) }));
  });
  return draft;
}

function createdAtBounds({ mode, start, end }) {
  if (!start || (mode === 'between' && (!end || end < start))) return null;
  const day = startOfDay(parseISO(start));
  if (mode === 'before') return { lt: day.toISOString() };
  if (mode === 'after') return { gte: addDays(day, 1).toISOString() };
  return {
    gte: day.toISOString(),
    lt: addDays(startOfDay(parseISO(end)), 1).toISOString(),
  };
}

export function exportFilters(draft) {
  const { created_at: createdAt, ...choices } = draft;
  if (Object.values(choices).some(items => !items.length)) return null;
  const filters = Object.fromEntries(
    Object.entries(choices).map(([key, items]) => [
      key,
      items.map(item => item.id),
    ])
  );
  if (!createdAt) return filters;
  const bounds = createdAtBounds(createdAt);
  return bounds ? { ...filters, created_at: bounds } : null;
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
