import {
  findNumberGroups,
  isolateNumbers,
  isolateNumbersInElement,
} from '../bidiNumbers';
import MessageFormatter from '../MessageFormatter';

const found = text =>
  findNumberGroups(text).map(({ start, end }) => text.slice(start, end));

describe('#findNumberGroups', () => {
  it.each([
    ['landline', 'شماره من 021-88776655 است', ['021-88776655']],
    ['Persian digits', 'شماره من ۰۲۱-۸۸۷۷۶۶۵۵ است', ['۰۲۱-۸۸۷۷۶۶۵۵']],
    ['Arabic digits', 'رقمي ٠٢١-٨٨٧٧٦٦٥٥', ['٠٢١-٨٨٧٧٦٦٥٥']],
    ['spaces', 'با ۰۹۱۲ ۳۴۵ ۶۷۸۹ تماس بگیرید', ['۰۹۱۲ ۳۴۵ ۶۷۸۹']],
    ['area code in brackets', 'تلفن (021) 88776655', ['(021) 88776655']],
    ['no space after the brackets', 'تلفن (۰۲۱)۸۸۷۷۶۶۵۵', ['(۰۲۱)۸۸۷۷۶۶۵۵']],
    ['area code without a zero', 'تلفن (415) 555-2671', ['(415) 555-2671']],
    [
      'no zero',
      'تلفن 415 555-2671 یا ۹۱۲ ۳۴۵ ۶۷۸۹',
      ['415 555-2671', '۹۱۲ ۳۴۵ ۶۷۸۹'],
    ],
    [
      'a leading 1',
      'تلفن 1 415 555 2671 یا 1 (415) 555-2671',
      ['1 415 555 2671', '1 (415) 555-2671'],
    ],
    [
      'spaces and hyphens that do not break',
      'تلفن +1\u00a0415\u00a0555\u00a02671 یا (021)\u00a08877\u202f6655 یا 021\u201188776655',
      [
        '+1\u00a0415\u00a0555\u00a02671',
        '(021)\u00a08877\u202f6655',
        '021\u201188776655',
      ],
    ],
    [
      'a count before it',
      'اتاق 120 021 8877 6655، اتاق 1 021 887 7665',
      ['021 8877 6655', '021 887 7665'],
    ],
    [
      'country code and brackets',
      'با +98(21)88776655 یا +1 (415) 555-2671 تماس',
      ['+98(21)88776655', '+1 (415) 555-2671'],
    ],
    [
      'brackets of the sentence',
      '(تلفن 021-88776655) یا 021-44332211 (10 خط) یا (021 88776655)',
      ['021-88776655', '021-44332211', '021 88776655'],
    ],
    ['no space before it', 'تلفن:021-88776655', ['021-88776655']],
    ['no space after it', 'با 021-88776655تماس', ['021-88776655']],
    ['country code', 'با +98 21 8877 6655 تماس', ['+98 21 8877 6655']],
    ['one-digit area code', 'با +33 6 12 34 56 78 تماس', ['+33 6 12 34 56 78']],
    ['country code, one piece', 'با +982188776655 تماس', ['+982188776655']],
    [
      'two phone numbers',
      'تلفن 021-88776655 09123456789 +98 912 345 6789',
      ['021-88776655', '+98 912 345 6789'],
    ],
    ['card', 'کارت 6037 9912 3456 7890 است', ['6037 9912 3456 7890']],
    ['postal code', 'کد پستی ۱۲۳۴۵-۶۷۸۹۰', ['۱۲۳۴۵-۶۷۸۹۰']],
    ['date', 'تاریخ 1403-05-12 و ۱۴۰۳-۵-۲', ['1403-05-12', '۱۴۰۳-۵-۲']],
    [
      'date after a phone',
      '021-88776655 1403-05-12',
      ['021-88776655', '1403-05-12'],
    ],
    ['signs', 'دمای -5 تا +۴۰.۵ درجه', ['-5', '+۴۰.۵']],
  ])('finds %s', (_, text, numbers) => {
    expect(found(text)).toEqual(numbers);
  });

  it.each([
    ['price', 'قیمت 1,250,000 و ۱٬۲۵۰٬۰۰۰ تومان'],
    ['time and slash date', 'ساعت 14:30 در ۱۴۰۳/۰۵/۱۲'],
    ['ranges', '۳-۵ روز، سال 1402-1403'],
    ['steps', 'مراحل 1-2-3'],
    ['separate numbers', 'سفارش 12 34 و 1024 2048 و 100 200 300'],
    ['item number before a phone', '(12) 09121234567 و (۱۰۱) ۰۹۱۲۱۲۳۴۵۶۷'],
    ['hyphen after a word', 'کد کالا-5'],
    ['order code', 'سفارش ORD-2024-08-0002'],
    ['link', 'https://example.com/021-88776655'],
    ['version', 'نسخه v1-2024-08-02'],
  ])('leaves out: %s', (_, text) => {
    expect(found(text)).toEqual([]);
  });
});

describe('#isolateNumbers', () => {
  it('adds direction characters around the number only', () => {
    expect(isolateNumbers('تلفن 021-88776655 است')).toBe(
      'تلفن \u2066\u202d021-88776655\u202c\u2069 است'
    );
  });

  it('keeps every number of the text', () => {
    const text = 'تاریخ 1403-05-12 یا ۱۴۰۳-۰۵-۱۳';
    const controls = /[\u202c\u202d\u2066\u2069]/g;
    expect(isolateNumbers(text).match(controls)).toHaveLength(8);
    expect(isolateNumbers(text).replace(controls, '')).toBe(text);
  });

  it.each(['Call 021-88776655', 'سلام', '', undefined])(
    'does not change %j',
    text => {
      expect(isolateNumbers(text)).toBe(text);
    }
  );
});

describe('#isolateNumbersInElement', () => {
  const isolated = html => {
    const root = document.createElement('div');
    root.innerHTML = html;
    isolateNumbersInElement(root);
    return root.innerHTML;
  };

  it('wraps every number of an RTL text', () => {
    expect(isolated('<p>تلفن 021-88776655 تا <b>1403-05-12</b>، -5</p>')).toBe(
      '<p>تلفن <bdo dir="ltr">021-88776655</bdo> تا <b><bdo dir="ltr">1403-05-12</bdo></b>، <bdo dir="ltr">-5</bdo></p>'
    );
  });

  it('keeps a number with &nbsp; in it together', () => {
    expect(isolated('<p>+1&nbsp;415&nbsp;555&nbsp;2671 تلفن</p>')).toBe(
      '<p><bdo dir="ltr">+1&nbsp;415&nbsp;555&nbsp;2671</bdo> تلفن</p>'
    );
  });

  it.each([
    '<p>Call 021-88776655</p>',
    '<style>p { margin: -5; }</style><p>سلام</p>',
  ])('does not change %s', html => {
    expect(isolated(html)).toBe(html);
  });
});

describe('numbers in a formatted message', () => {
  const html = text => new MessageFormatter(text).formattedMessage;

  it('keeps a number in reading order in RTL text', () => {
    expect(html('شماره من 021-88776655 است')).toContain(
      'شماره من <bdo dir="ltr">021-88776655</bdo> است'
    );
  });

  it('works inside bold text, links and lists', () => {
    expect(html('شماره **021-88776655**')).toContain(
      '<strong><bdo dir="ltr">021-88776655</bdo></strong>'
    );
    expect(html('[۰۲۱-۸۸۷۷۶۶۵۵](https://example.com) را ببینید')).toContain(
      '><bdo dir="ltr">۰۲۱-۸۸۷۷۶۶۵۵</bdo></a>'
    );
    expect(html('شماره‌ها:\n\n- 021-88776655')).toContain(
      '<bdo dir="ltr">021-88776655</bdo>'
    );
  });

  it('joins the parts of a number that is partly bold or linked', () => {
    const open = '<bdo dir="ltr" class="[unicode-bidi:bidi-override]">';
    expect(html('**021** 8877 6655 تلفن')).toContain(
      `<strong>${open}021</bdo></strong>${open} 8877 6655</bdo> تلفن`
    );
    expect(html('تلفن +98 21 **8877** 6655 و 1403-05-12')).toContain(
      `تلفن ${open}+98 21 </bdo><strong>${open}8877</bdo></strong>${open} 6655</bdo> و <bdo dir="ltr">1403-05-12</bdo>`
    );
  });

  it('keeps every number when a text has several', () => {
    const message = html('تلفن -1 و **-2 و 021**-88776655 و -3\n-4');
    const numbers = [...message.matchAll(/<bdo[^>]*>([^<]*)/g)];
    expect(numbers.map(([, number]) => number)).toEqual([
      '-1',
      '-2',
      '021',
      '-88776655',
      '-3',
      '-4',
    ]);
  });

  it('works in table cells that can hold a list', () => {
    const formatter = new MessageFormatter(
      '| تلفن |\n| --- |\n| 021 8877 6655 |\n| <ul><li>۰۲۱-۴۴۳۳۲۲۱۱</li></ul> |'
    );
    formatter.renderTableCellLists();

    expect(formatter.formattedMessage).toContain(
      '<td><bdo dir="ltr">021 8877 6655</bdo></td>'
    );
    expect(formatter.formattedMessage).toContain(
      '<li><bdo dir="ltr">۰۲۱-۴۴۳۳۲۲۱۱</bdo> </li>'
    );
  });

  it('works with escaped characters', () => {
    const { body } = new DOMParser().parseFromString(
      html('\\-5 درجه، تلفن 021\\-88776655'),
      'text/html'
    );
    const numbers = [...body.querySelectorAll('bdo')];
    expect(numbers.map(({ textContent }) => textContent).join('')).toBe(
      '-5021-88776655'
    );
  });

  it('does not join numbers across code or lines', () => {
    expect(html('تلفن `021` 8877 6655')).not.toContain('<bdo');
    expect(html('تلفن 021\n8877 6655')).not.toContain('<bdo');
  });

  it('does not touch code, links or LTR messages', () => {
    expect(html('کد `021-88776655`')).toContain('<code>021-88776655</code>');
    expect(html('سلام https://example.com/021-88776655')).not.toContain('<bdo');
    expect(html('Call 021-88776655 now')).toBe(
      '<p>Call 021-88776655 now</p>\n'
    );
  });

  it('counts the items of a Persian list in Persian', () => {
    expect(html('مراحل:\n\n1. باز کردن Settings')).toContain('list-[persian]');
    expect(html('الخطوات:\n\n1. افتح الإعدادات')).toContain('<ol>');
    expect(html('Ask گودرز جعفری to:\n\n1. Open the settings page')).toContain(
      '<ol>'
    );
  });

  it('keeps the plain text clean for copying and search', () => {
    const text = 'شماره من 021-88776655 است';
    expect(new MessageFormatter(text).plainText.trim()).toBe(text);
  });

  it('still escapes HTML', () => {
    expect(html('سلام <b>021-88776655</b>')).toContain(
      '&lt;b&gt;<bdo dir="ltr">021-88776655</bdo>&lt;/b&gt;'
    );
  });
});
