// A date custom attribute is a calendar day, not an instant. Values like `2026-11-27` (written by the
// API) and the UTC midnight this UI stores (`2026-11-27T00:00:00.000Z`) are read as that local day;
// `new Date(value)` would show the previous day west of UTC (e.g. 26/11 in UTC-5).
const DATE_ONLY =
  /^(\d{4})-(\d{2})-(\d{2})(?:T00:00(?::00(?:\.0+)?)?(?:Z|[+-]00:?00))?$/;

export const parseDateAttribute = value => {
  const match = DATE_ONLY.exec(String(value ?? '').trim());
  if (!match) return new Date(value);
  const [, year, month, day] = match.map(Number);
  return new Date(year, month - 1, day);
};

// YYYY-MM-DD of the local day, for <input type="date">
export const toDateInputValue = date =>
  [
    date.getFullYear(),
    String(date.getMonth() + 1).padStart(2, '0'),
    String(date.getDate()).padStart(2, '0'),
  ].join('-');
