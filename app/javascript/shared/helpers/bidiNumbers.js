import { getTextDirection, hasRTLText } from './textDirection';

// Latin, Arabic (٠-٩) and Persian (۰-۹) digits.
const DIGIT = '[0-9\\u0660-\\u0669\\u06f0-\\u06f9]';
const ZERO = '[0\\u0660\\u06f0]';
// With the kinds that keep a number on one line, such as &nbsp; in emails.
const SPACE = '[ \\u00a0\\u2007\\u202f]';
const HYPHEN = '[\\u2010\\u2011-]';
const SEPARATOR = `(?:${SPACE}|${HYPHEN})`;

const CARD = `${DIGIT}{4}(?:${SPACE}${DIGIT}{4}){3}`;
const POSTAL_CODE = `${DIGIT}{5}${HYPHEN}${DIGIT}{5}`;
// 1403-05-12, 415-555-2671. Six digits or more, so "1-2-3" is left alone.
const HYPHENATED = `(?=(?:${HYPHEN}?${DIGIT}){6})${DIGIT}{1,8}(?:${HYPHEN}${DIGIT}{1,8}){2,4}`;
const DATE_AHEAD = `(?=${DIGIT}{4}${HYPHEN}${DIGIT}{1,2}${HYPHEN})`;
const COUNTRY_CODE = `\\+${DIGIT}{1,4}(?:${SEPARATOR}${DIGIT}(?!${DIGIT}))?`;
// The 1 of "1 415 555 2671" and "1 (415) 555-2671".
const LEADING_ONE = `(?:[1\\u0661\\u06f1]${SEPARATOR})?`;
const AREA_CODE = `${ZERO}${DIGIT}{0,4}`;
const THREE_DIGITS = `(?!${ZERO})${DIGIT}{3}`;
// (415) 555-2671. Other numbers in brackets mostly count things: "(12) 0912...".
const AREA_CODE_WITHOUT_ZERO = `${THREE_DIGITS}(?=\\)${SEPARATOR}?${THREE_DIGITS}${SEPARATOR}${DIGIT}{2})`;
const PHONE_START =
  `(?:${COUNTRY_CODE}${SEPARATOR}?\\(${DIGIT}{1,5}|\\(${AREA_CODE}|` +
  `${LEADING_ONE}\\(${AREA_CODE_WITHOUT_ZERO})\\)${SEPARATOR}?|` +
  `(?:${COUNTRY_CODE}|${AREA_CODE})${SEPARATOR}`;
const PHONE_PART = `(?!${DATE_AHEAD})${DIGIT}{2,8}`;
// 415 555 2671, 912 345 6789
const PHONE_WITHOUT_ZERO = `${LEADING_ONE}${THREE_DIGITS}${SEPARATOR}${THREE_DIGITS}${SEPARATOR}${DIGIT}{4}`;
const PHONE =
  `\\+${DIGIT}{7,15}|` +
  `(?=[+(]?(?:(?:${SEPARATOR}|[()]){0,3}${DIGIT}){7})(?:${PHONE_START})` +
  `${PHONE_PART}(?:${SEPARATOR}${PHONE_PART}){0,4}|${PHONE_WITHOUT_ZERO}`;
const SIGNED = `[+\\-\\u2212]${DIGIT}+(?:[.,:/\\u066b\\u066c]${DIGIT}+)*`;

// The character before is matched too, since older Safari has no lookbehind.
const NUMBER_GROUPS = new RegExp(
  `(?:(^|[^\\w\\u0660-\\u0669\\u06f0-\\u06f9\\u2010\\u2011+\\-/@=&#%])(${CARD}|${HYPHENATED}|${POSTAL_CODE}|${PHONE})|` +
    `(^|[\\s([«"':،؛])(${SIGNED}))(?!${HYPHEN}?${DIGIT}|[A-Za-z_])`,
  'g'
);

// Left-to-right isolate and override, and the characters that close them.
const OPEN = '\u2066\u202d';
const CLOSE = '\u202c\u2069';
export const DIRECTION_CHARACTERS = `[${OPEN}${CLOSE}]`;

/**
 * Numbers that the browser draws in the wrong order next to RTL text, e.g.
 * "021-88776655" as "88776655-021" and "+98" as "98+". Prices, times and dates
 * with a slash are drawn correctly, and a range like "3-5" follows the sentence.
 *
 * @param {string} text
 * @returns {{start: number, end: number}[]}
 */
export const findNumberGroups = text =>
  [...text.matchAll(NUMBER_GROUPS)].map(match => {
    const start = match.index + (match[1] ?? match[3]).length;
    return { start, end: match.index + match[0].length };
  });

// Joins the parts of a number that is partly bold or linked, since the browser
// isolates each <bdo> and draws them from right to left.
export const SPLIT_NUMBER_CLASS = '[unicode-bidi:bidi-override]';

// Persian and Urdu have letters that Arabic does not, and digits of their own.
const PERSIAN_LETTER = /[\u067e\u0686\u0698\u06a9\u06af\u06cc]/;

export const usesPersianDigits = text =>
  PERSIAN_LETTER.test(text) && getTextDirection(text) === 'rtl';

// Counts the items of an ordered list with ۱، ۲، ۳.
export const PERSIAN_LIST_CLASS = '!list-[persian]';

/**
 * Keeps those numbers in reading order inside a plain text, using invisible
 * direction characters. For display only: do not store or copy the result.
 *
 * @param {string} text
 * @returns {string}
 */
export const isolateNumbers = text => {
  if (!text || !hasRTLText(text)) return text;

  return text.replace(
    NUMBER_GROUPS,
    (match, before, number, beforeSigned, signed) =>
      `${before ?? beforeSigned}${OPEN}${number ?? signed}${CLOSE}`
  );
};

/**
 * Does the same for HTML that is already on the page, such as an email, by
 * wrapping the numbers in <bdo>.
 *
 * @param {Element} root
 */
export const isolateNumbersInElement = root => {
  if (!hasRTLText(root.textContent)) return;

  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  const texts = [];
  while (walker.nextNode()) texts.push(walker.currentNode);

  texts.forEach(text => {
    if (text.parentElement.matches('style, bdo')) return;

    const { data } = text;
    const parts = document.createDocumentFragment();
    let position = 0;
    findNumberGroups(data).forEach(({ start, end }) => {
      const number = document.createElement('bdo');
      number.dir = 'ltr';
      number.textContent = data.slice(start, end);
      parts.append(data.slice(position, start), number);
      position = end;
    });
    if (!position) return;

    parts.append(data.slice(position));
    text.replaceWith(parts);
  });
};

// For an element whose HTML comes from `v-dompurify-html`, placed after it.
export const vIsolateNumbers = {
  mounted: isolateNumbersInElement,
  updated: isolateNumbersInElement,
};
