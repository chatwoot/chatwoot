import { getHTMLDirection, getTextDirection } from '../textDirection';

describe('#getTextDirection', () => {
  it.each([
    ['Persian', 'سلام، وقت بخیر!'],
    ['Arabic', 'مرحبا، كيف حالك؟'],
    ['Hebrew', 'שלום, מה שלומך?'],
    ['Latin first word', 'iPhone 15 Pro در انبار موجود است (رنگ Black).'],
    ['short text with a product name', 'iPhone 15 دارید؟'],
    ['mostly Latin product name', 'قیمت Samsung Galaxy S24 Ultra چنده؟'],
    ['link', 'https://example.com/products/a-b-c را ببینید'],
    ['link label', '[مشاهده سفارش](https://example.com/orders/42)'],
    ['mention', '[@Goudarz](mention://user/1/Goudarz) لطفا بررسی کن'],
    ['code only', '`سلام دنیا`'],
  ])('returns rtl for RTL text: %s', (_, text) => {
    expect(getTextDirection(text)).toBe('rtl');
  });

  it.each([
    ['English', 'Hello! How can I help you today?'],
    ['English with a Persian name', 'Please call گودرز جعفری tomorrow morning'],
    ['Persian code', 'Use `سلام دنیای من` as the title'],
    ['mention', '[@گودرز جعفری](mention://user/1/goudarz) please check this!'],
    ['link only', 'https://example.com/help/'],
    ['email only', 'sanaz@example.com'],
    ['phone number', '+98 21 1234 5678'],
    ['phone number with Persian digits', '۰۲۱ ۱۲۳۴ ۵۶۷۸'],
    ['Persian digits after a word', 'Phone:۰۲۱ call now!'],
    ['Arabic digits after a word', 'Phone:٠٢١ call now!'],
    ['Chinese', '你好，请问有货吗？'],
  ])('returns ltr for LTR text: %s', (_, text) => {
    expect(getTextDirection(text)).toBe('ltr');
  });

  it.each([undefined, null, '', '   ', '👍', '؟!'])(
    'returns undefined when there is nothing to detect: %s',
    text => {
      expect(getTextDirection(text)).toBeUndefined();
    }
  );

  it('decides by the beginning of a long text', () => {
    const text = 'Hello there. '.repeat(100) + 'سلام '.repeat(1000);
    expect(getTextDirection(text)).toBe('ltr');
  });
});

describe('#getHTMLDirection', () => {
  it.each([
    [
      'rtl',
      '<style>p { color: red }</style><p>&#1587;&#1604;&#1575;&#1605;</p>',
    ],
    ['rtl', '<div>&nbsp;</div><p>سلام</p><p>Chatwoot</p>'],
    ['ltr', '<p>Hello</p><p>سلام</p><p>and</p><p>welcome</p>'],
    ['ltr', 'Hello &amp; welcome'],
    [undefined, ''],
    [undefined, null],
  ])('is %s for %s', (direction, html) => {
    expect(getHTMLDirection(html)).toBe(direction);
  });
});
