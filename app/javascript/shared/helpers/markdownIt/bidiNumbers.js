import {
  findNumberGroups,
  PERSIAN_LIST_CLASS,
  SPLIT_NUMBER_CLASS,
  usesPersianDigits,
} from '../bidiNumbers';
import { hasRTLText } from '../textDirection';

const createToken = (state, type, content) => {
  const token = new state.Token(type, '', 0);
  token.content = content;
  return token;
};

const isText = ({ type }) => type === 'text' || type === 'text_special';

// Bold and link marks show nothing, so a number can continue after them.
// Anything else that is not text, like an image or a line break, ends it.
const visibleText = token => {
  if (isText(token)) return token.content;
  return token.nesting ? '' : '\n';
};

const isolateNumbersInLine = (state, children) => {
  const numbers = findNumberGroups(children.map(visibleText).join(''));
  if (!numbers.length) return children;

  let lineOffset = 0;
  let index = 0;
  return children.flatMap(token => {
    const offset = lineOffset;
    lineOffset += visibleText(token).length;
    const { content } = token;
    if (!isText(token) || !content) return [token];

    const tokens = [];
    let position = 0;
    // Both lists are in order, so each number is looked at only where it is.
    while (numbers[index]?.start < lineOffset) {
      const number = numbers[index];
      const start = Math.max(number.start - offset, 0);
      const end = Math.min(number.end - offset, content.length);
      const isSplit = end - start < number.end - number.start;
      const className = isSplit ? ` class="${SPLIT_NUMBER_CLASS}"` : '';
      tokens.push(
        createToken(state, 'text', content.slice(position, start)),
        createToken(state, 'html_inline', `<bdo dir="ltr"${className}>`),
        createToken(state, 'text', content.slice(start, end)),
        createToken(state, 'html_inline', '</bdo>')
      );
      position = end;
      if (number.end > lineOffset) break; // Continues in the next text.
      index += 1;
    }
    if (!tokens.length) return [token];
    return [...tokens, createToken(state, 'text', content.slice(position))];
  });
};

// Phone numbers, card numbers and dates keep their reading order in RTL text.
export default function bidiNumbersPlugin(md) {
  // Runs before `table-cell-lists`, which turns the text of table cells into HTML.
  md.core.ruler.before('text_join', 'bidi-numbers', state => {
    const fullText = state.env.fullText ?? state.src;
    if (!hasRTLText(fullText)) return;
    const isPersian = usesPersianDigits(fullText);
    state.tokens.forEach(token => {
      if (isPersian && token.type === 'ordered_list_open') {
        token.attrJoin('class', PERSIAN_LIST_CLASS);
      }
      if (token.type !== 'inline') return;
      token.children = isolateNumbersInLine(state, token.children);
    });
  });
}
