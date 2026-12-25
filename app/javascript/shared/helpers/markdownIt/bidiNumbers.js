import {
  findNumberGroups,
  PERSIAN_LIST_CLASS,
  usesPersianDigits,
} from '../bidiNumbers';
import { hasRTLText } from '../textDirection';

const createToken = (state, type, content) => {
  const token = new state.Token(type, '', 0);
  token.content = content;
  return token;
};

const isolateNumbersInToken = (state, token) => {
  if (token.type !== 'text') return [token];

  const { content } = token;
  let position = 0;
  const tokens = findNumberGroups(content).flatMap(({ start, end }) => {
    const before = content.slice(position, start);
    position = end;
    return [
      createToken(state, 'text', before),
      createToken(state, 'html_inline', '<bdo dir="ltr">'),
      createToken(state, 'text', content.slice(start, end)),
      createToken(state, 'html_inline', '</bdo>'),
    ];
  });
  return [...tokens, createToken(state, 'text', content.slice(position))];
};

// Phone numbers, card numbers and dates keep their reading order in RTL text.
export default function bidiNumbersPlugin(md) {
  md.core.ruler.push('bidi-numbers', state => {
    if (!hasRTLText(state.src)) return;
    const isPersian = usesPersianDigits(state.src);
    state.tokens.forEach(token => {
      if (isPersian && token.type === 'ordered_list_open') {
        token.attrJoin('class', PERSIAN_LIST_CLASS);
      }
      if (token.type !== 'inline') return;
      token.children = token.children.flatMap(child =>
        isolateNumbersInToken(state, child)
      );
    });
  });
}
