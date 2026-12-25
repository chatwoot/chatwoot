import {
  ArticleMarkdownTransformer,
  EditorState,
  fullSchema,
  EditorView,
} from '@chatwoot/prosemirror-schema';
import {
  createDirectionAttributes,
  createNumberDecorations,
} from '../bidiEditorProps';

const stateFor = markdown =>
  EditorState.create({
    doc: new ArticleMarkdownTransformer(fullSchema).parse(markdown),
  });

const decoratedText = markdown => {
  const state = stateFor(markdown);
  return createNumberDecorations()(state)
    .find()
    .map(({ from, to }) => state.doc.textBetween(from, to));
};

describe('createNumberDecorations', () => {
  it('marks numbers in paragraphs, lists and bold text', () => {
    expect(
      decoratedText(
        'تلفن 021-88776655 است\n\n- تاریخ ۱۴۰۳-۰۵-۱۲\n- **021**-88776655'
      )
    ).toEqual(['021-88776655', '۱۴۰۳-۰۵-۱۲', '021-88776655']);
  });

  it('marks a paragraph that holds only a number when the text is RTL', () => {
    expect(decoratedText('شماره ما:\n\n+98 21 8877 6655')).toEqual([
      '+98 21 8877 6655',
    ]);
  });

  it('joins the parts of a number that is partly bold', () => {
    const view = new EditorView(null, {
      state: stateFor('**021**-88776655 تلفن 021-88776655'),
      decorations: createNumberDecorations(),
    });
    const numbers = [...view.dom.querySelectorAll('bdo')];
    view.destroy();

    expect(numbers.map(({ textContent }) => textContent)).toEqual([
      '021',
      '-88776655',
      '021-88776655',
    ]);
    expect(numbers.map(({ className }) => className)).toEqual([
      '[unicode-bidi:bidi-override]',
      '[unicode-bidi:bidi-override]',
      '',
    ]);
  });

  it('marks a Persian ordered list, which counts in Persian', () => {
    expect(decoratedText('مراحل:\n\n1. ذخیره کنید')).toEqual(['ذخیره کنید']);
    expect(decoratedText('الخطوات:\n\n1. احفظ')).toEqual([]);
  });

  it('leaves code blocks and LTR text alone', () => {
    expect(decoratedText('سلام\n\n```\n021-88776655\n```')).toEqual([]);
    expect(decoratedText('Call 021-88776655')).toEqual([]);
  });

  it('computes them once per document', () => {
    const decorations = createNumberDecorations();
    const state = stateFor('تلفن 021-88776655');

    expect(decorations(state)).toBe(decorations(state));
  });
});

describe('createDirectionAttributes', () => {
  it('follows the text and leaves an empty text to the interface', () => {
    const attributes = createDirectionAttributes(doc => doc.textContent);

    expect(attributes(stateFor('iPhone 15 دارید؟'))).toEqual({ dir: 'rtl' });
    expect(attributes(stateFor('Hello!'))).toEqual({ dir: 'ltr' });
    expect(attributes(stateFor(''))).toEqual({});
  });

  it('reads the text once per document', () => {
    const getText = vi.fn(doc => doc.textContent);
    const attributes = createDirectionAttributes(getText);
    const state = stateFor('سلام');
    attributes(state);
    attributes(state);

    expect(getText).toHaveBeenCalledTimes(1);
  });
});
