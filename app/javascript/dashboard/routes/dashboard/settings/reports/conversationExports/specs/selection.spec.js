import {
  dateSelection,
  exportFilters,
  initialFilterDraft,
  presetSelection,
  reportExportFilters,
} from '../selection';

describe('conversation export selection', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date(2026, 11, 4, 10));
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('preserves report dates and supported entity filters and drops chart settings', () => {
    const start = new Date(2026, 10, 1);
    const end = new Date(2026, 10, 2);
    const inherited = reportExportFilters({
      from: +start / 1000,
      to: +end / 1000 - 1,
      groupBy: 'day',
      businessHours: true,
      inboxes: { id: 12 },
    });
    expect(inherited).toEqual({
      created_at: { gte: start.toISOString(), lt: end.toISOString() },
      inbox_ids: [12],
    });
    expect(
      exportFilters(initialFilterDraft(inherited, { inbox_ids: [] }))
    ).toEqual(inherited);
  });

  it.each([
    [2026, 2, 8],
    [2026, 10, 1],
  ])(
    'round trips a complete calendar day across offset changes (%i, %i, %i)',
    (year, month, day) => {
      const start = new Date(year, month, day);
      const exclusiveEnd = new Date(year, month, day + 1);
      const bounds = reportExportFilters({
        from: start.getTime() / 1000,
        to: exclusiveEnd.getTime() / 1000 - 1,
      }).created_at;
      expect(bounds).toEqual({
        gte: start.toISOString(),
        lt: exclusiveEnd.toISOString(),
      });
      expect(
        exportFilters({ created_at: dateSelection(bounds) }).created_at
      ).toEqual(bounds);
    }
  );

  it('reads before, after and between dates as bounds and holds back an unfinished range', () => {
    const start = new Date(2026, 10, 1);
    const end = new Date(2026, 10, 2);
    expect(
      exportFilters({ created_at: { mode: 'after', start: '2026-11-01' } })
    ).toEqual({ created_at: { gte: end.toISOString() } });
    expect(
      exportFilters({ created_at: { mode: 'before', start: '2026-11-01' } })
    ).toEqual({ created_at: { lt: start.toISOString() } });
    expect(
      exportFilters({
        created_at: { mode: 'between', start: '2026-11-01', end: '' },
      })
    ).toBeNull();
    expect(
      exportFilters({
        created_at: { mode: 'between', start: '2026-11-02', end: '2026-11-01' },
      })
    ).toBeNull();
  });

  it('keeps an inherited open-ended date as before or after', () => {
    const day = new Date(2026, 10, 1).toISOString();
    expect(dateSelection({ lt: day })).toEqual({
      mode: 'before',
      start: '2026-11-01',
      end: '',
    });
    expect(dateSelection({ gte: day })).toEqual({
      mode: 'after',
      start: '2026-10-31',
      end: '',
    });
    expect(
      exportFilters({ created_at: dateSelection({ gte: day }) }).created_at
    ).toEqual({ gte: day });
  });

  it('starts a new date filter on the last 7 days', () => {
    expect(dateSelection()).toEqual({
      mode: 'last7days',
      start: '2026-11-28',
      end: '2026-12-04',
    });
  });

  it('fills each preset from today', () => {
    expect(presetSelection('last30days')).toEqual({
      mode: 'last30days',
      start: '2026-11-05',
      end: '2026-12-04',
    });
    expect(presetSelection('lastYear')).toEqual({
      mode: 'lastYear',
      start: '2025-12-04',
      end: '2026-12-04',
    });
  });

  it('opens on the preset that matches the report range and on a custom range otherwise', () => {
    const lastWeek = reportExportFilters({
      from: new Date(2026, 10, 28).getTime() / 1000,
      to: new Date(2026, 11, 5).getTime() / 1000 - 1,
    }).created_at;
    expect(dateSelection(lastWeek).mode).toBe('last7days');
    const twoDays = reportExportFilters({
      from: new Date(2026, 10, 1).getTime() / 1000,
      to: new Date(2026, 10, 3).getTime() / 1000 - 1,
    }).created_at;
    expect(dateSelection(twoDays)).toEqual({
      mode: 'between',
      start: '2026-11-01',
      end: '2026-11-02',
    });
  });

  it('holds the export back while a visible filter has no value', () => {
    expect(exportFilters({ team_ids: [] })).toBeNull();
    expect(
      exportFilters({ team_ids: [{ id: 7, name: 'Support' }, { id: 'none' }] })
    ).toEqual({ team_ids: [7, 'none'] });
    expect(exportFilters({})).toEqual({});
  });

  it('keeps inherited ids selectable before their names load and skips unset filters', () => {
    expect(
      initialFilterDraft(
        { inbox_ids: [12], team_ids: [] },
        { inbox_ids: [], team_ids: [] }
      )
    ).toEqual({ inbox_ids: [{ id: 12, name: '12' }] });
  });
});
