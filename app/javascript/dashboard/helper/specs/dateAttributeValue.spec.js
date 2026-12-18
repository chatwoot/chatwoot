import { parseDateAttribute, toDateInputValue } from '../dateAttributeValue';

// The bug only shows west of UTC (`new Date('2026-11-27')` is the evening of the 26th there),
// so these expectations hold in every timezone: run with TZ=America/Guayaquil to see it.
const localDay = date => [
  date.getFullYear(),
  date.getMonth() + 1,
  date.getDate(),
];

describe('dateAttributeValue', () => {
  describe('parseDateAttribute', () => {
    it('reads a YYYY-MM-DD value as that local day', () => {
      expect(localDay(parseDateAttribute('2026-11-27'))).toEqual([
        2026, 11, 27,
      ]);
    });

    it('reads the UTC midnight stored by the dashboard as that local day', () => {
      [
        '2026-11-28T00:00:00.000Z',
        '2026-11-28T00:00:00Z',
        '2026-11-28T00:00:00+00:00',
      ].forEach(value => {
        expect(localDay(parseDateAttribute(value))).toEqual([2026, 11, 28]);
      });
    });

    it('keeps other timestamps as instants', () => {
      const value = '2026-11-28T15:30:00.000Z';
      expect(parseDateAttribute(value).getTime()).toBe(
        new Date(value).getTime()
      );
    });

    it('falls back to the Date parser for anything else', () => {
      expect(Number.isNaN(parseDateAttribute('not a date').getTime())).toBe(
        true
      );
    });
  });

  describe('toDateInputValue', () => {
    it('formats the local day for a date input', () => {
      expect(toDateInputValue(new Date(2026, 0, 5))).toBe('2026-01-05');
      expect(toDateInputValue(parseDateAttribute('2026-11-27'))).toBe(
        '2026-11-27'
      );
    });
  });
});
