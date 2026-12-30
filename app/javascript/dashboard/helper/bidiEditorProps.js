import { Decoration, DecorationSet } from 'prosemirror-view';
import {
  findNumberGroups,
  PERSIAN_LIST_CLASS,
  SPLIT_NUMBER_CLASS,
  usesPersianDigits,
} from 'shared/helpers/bidiNumbers';
import { getTextDirection, hasRTLText } from 'shared/helpers/textDirection';

// Stands in for images and mentions, which take up one position in the document.
const OBJECT_REPLACEMENT = '\ufffc';

const buildDecorations = doc => {
  const content = doc.textBetween(0, doc.content.size, ' ');
  if (!hasRTLText(content)) return DecorationSet.empty;

  const isPersian = usesPersianDigits(content);
  const decorations = [];
  doc.descendants((node, position) => {
    if (isPersian && node.type.name === 'ordered_list') {
      const end = position + node.nodeSize;
      decorations.push(
        Decoration.node(position, end, { class: PERSIAN_LIST_CLASS })
      );
    }
    if (!node.isTextblock) return true;
    if (node.type.spec.code) return false;

    const text = node.textBetween(
      0,
      node.content.size,
      undefined,
      OBJECT_REPLACEMENT
    );
    const blockStart = position + 1;
    const childEnds = [];
    node.forEach((child, offset) => childEnds.push(offset + child.nodeSize));
    let index = 0;
    findNumberGroups(text).forEach(({ start, end }) => {
      while (childEnds[index] <= start) index += 1;
      const isSplit = end > childEnds[index];
      decorations.push(
        Decoration.inline(blockStart + start, blockStart + end, {
          nodeName: 'bdo',
          dir: 'ltr',
          ...(isSplit && { class: SPLIT_NUMBER_CLASS }),
        })
      );
    });
    return false;
  });
  return DecorationSet.create(doc, decorations);
};

/**
 * Remembers the result for the latest document. ProseMirror asks for the props
 * of a view on every update, including cursor moves, and never edits a document
 * in place.
 */
export const oncePerDoc = compute => {
  let latest = {};
  return doc => {
    if (latest.doc !== doc) latest = { doc, value: compute(doc) };
    return latest.value;
  };
};

/**
 * `attributes` prop of an EditorView: writes in the direction of the text, as it
 * will be shown to the reader. An empty text keeps the interface direction.
 *
 * @param {Function} getText - markdown of a document
 */
export const createDirectionAttributes = getText => {
  const getDirection = oncePerDoc(doc => getTextDirection(getText(doc)));
  return ({ doc }) => {
    const dir = getDirection(doc);
    return dir ? { dir } : {};
  };
};

/**
 * `decorations` prop of an EditorView, the counterpart of the `bidiNumbers`
 * markdown plugin: phone numbers and dates are shown in reading order while
 * typing, and Persian lists count in Persian. The document does not change.
 */
export const createNumberDecorations = () => {
  const getDecorations = oncePerDoc(buildDecorations);
  return ({ doc }) => getDecorations(doc);
};
