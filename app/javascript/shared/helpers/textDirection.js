// Older browsers do not count Arabic digits (٠-٩) as part of the Arabic script.
const RTL_TEXT =
  /[\p{Script=Arabic}\p{Script=Hebrew}\p{Script=Syriac}\p{Script=Thaana}\u0660-\u0669]/u;
// Without the digits, which an English text can have too: "Phone:۰۲۱".
const RTL_LETTER = new RegExp(`(?=\\p{L})${RTL_TEXT.source}`, 'u');
const LETTER = /\p{L}/u;
const LETTER_OR_DIGIT = /[\p{L}\p{N}]/u;

// Code, mentions, links and emails say nothing about the language of a message.
const NON_PROSE =
  /```[\s\S]*?```|`[^`]*`|\[@[^[\]]*\]\(mention:[^)]*\)|https?:\/\/\S+|www\.\S+|[^\s@]{1,64}@\S+/gi;

const RTL_WORDS_THRESHOLD = 0.4;
// The beginning of a long text is enough to tell its direction.
const SAMPLE_LENGTH = 1000;

const getWords = text => text.split(/\s+/).filter(word => LETTER.test(word));

export const hasRTLText = text => RTL_TEXT.test(text);

/**
 * Direction of a message based on its own text, not on the interface language.
 * Works like `dir="auto"`, except that a text starting with a Latin word is
 * still RTL when enough of its words are, e.g. "iPhone 15 در انبار موجود است".
 *
 * @param {string} text - Plain or markdown text
 * @returns {'rtl'|'ltr'|undefined} undefined when the text has no letters or
 * digits, so that the element inherits the interface direction
 */
export const getTextDirection = text => {
  const sample = text?.slice(0, SAMPLE_LENGTH);
  if (!sample || !LETTER_OR_DIGIT.test(sample)) return undefined;

  const proseWords = getWords(sample.replace(NON_PROSE, ' '));
  const words = proseWords.length ? proseWords : getWords(sample);
  if (!words.length) return 'ltr';

  const rtlWords = words.filter(word => RTL_LETTER.test(word));
  const isRTL =
    RTL_LETTER.test(words[0]) ||
    rtlWords.length / words.length >= RTL_WORDS_THRESHOLD;

  return isRTL ? 'rtl' : 'ltr';
};

/**
 * Direction of the text in an HTML document, such as an email.
 *
 * @param {string} html
 * @returns {'rtl'|'ltr'|undefined}
 */
export const getHTMLDirection = html => {
  // The space keeps the words of neighbouring blocks apart.
  const { body } = new DOMParser().parseFromString(
    (html || '').replace(/</g, ' <'),
    'text/html'
  );
  body.querySelectorAll('style, script').forEach(element => element.remove());
  return getTextDirection(body.textContent.replace(/\s+/g, ' '));
};
