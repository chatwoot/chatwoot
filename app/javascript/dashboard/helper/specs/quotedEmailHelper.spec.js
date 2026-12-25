import { createI18n } from 'vue-i18n';
import { registerDashboardI18n } from 'dashboard/i18n/runtime';
import enConversation from 'dashboard/i18n/locale/en/conversation.json';
import {
  extractPlainTextFromHtml,
  getEmailSenderName,
  getEmailSenderEmail,
  getEmailDate,
  formatQuotedEmailDate,
  getInboxEmail,
  buildQuotedEmailHeader,
  buildQuotedEmailHeaderFromContact,
  buildQuotedEmailHeaderFromInbox,
  formatQuotedTextAsBlockquote,
  extractQuotedEmailText,
  appendQuotedTextToMessage,
} from '../quotedEmailHelper';

const QUOTED_AT = '2024-01-15T10:30:00Z';
const ENGLISH_QUOTED_DATE = 'Mon, Jan 15, 2024 at 10:30 AM';

const emailFromContact = {
  sender: { name: 'John Doe', email: 'john@example.com' },
  contentAttributes: {
    email: { date: QUOTED_AT },
  },
};

const useQuotedEmailI18n = (locale, messages) => {
  registerDashboardI18n(
    createI18n({
      legacy: false,
      locale,
      fallbackLocale: 'en',
      messages,
      missingWarn: false,
      fallbackWarn: false,
    })
  );
};

describe('quotedEmailHelper', () => {
  afterEach(() => {
    registerDashboardI18n(null);
  });
  describe('extractPlainTextFromHtml', () => {
    it('returns empty string for null or undefined', () => {
      expect(extractPlainTextFromHtml(null)).toBe('');
      expect(extractPlainTextFromHtml(undefined)).toBe('');
    });

    it('strips HTML tags and returns plain text', () => {
      const html = '<p>Hello <strong>world</strong></p>';
      const result = extractPlainTextFromHtml(html);
      expect(result).toBe('Hello world');
    });

    it('handles complex HTML structure', () => {
      const html = '<div><p>Line 1</p><p>Line 2</p></div>';
      const result = extractPlainTextFromHtml(html);
      expect(result).toContain('Line 1');
      expect(result).toContain('Line 2');
    });

    it('separates adjacent block elements with line breaks', () => {
      const html = '<p>Latest</p><p>Previous</p>';
      expect(extractPlainTextFromHtml(html)).toBe('Latest\nPrevious');
    });

    it('converts br tags to line breaks', () => {
      const html = '<p>Line 1<br>Line 2</p>';
      expect(extractPlainTextFromHtml(html)).toBe('Line 1\nLine 2');
    });

    it('ignores style tag content', () => {
      const html = '<style>.a { color: red; }</style><p>Hello</p>';
      expect(extractPlainTextFromHtml(html)).toBe('Hello');
    });

    it('preserves link destinations as markdown links', () => {
      const html =
        '<p>Click <a href="https://x.test/reset (1)">Reset password</a></p>';
      expect(extractPlainTextFromHtml(html)).toBe(
        'Click [Reset password](https://x.test/reset%20%281%29)'
      );
    });

    it('preserves blockquote nesting as quote markers', () => {
      const html =
        '<p>new text</p><blockquote><p>older</p><blockquote><p>oldest</p></blockquote></blockquote>';
      expect(extractPlainTextFromHtml(html)).toBe(
        'new text\n> older\n> > oldest'
      );
    });

    it('keeps only the label when the link matches its destination', () => {
      const html =
        '<a href="mailto:a@b.c">a@b.c</a> <a href="javascript:x()">bad</a>';
      expect(extractPlainTextFromHtml(html)).toBe('a@b.c bad');
    });

    it('keeps the mailto scheme when the label differs from the address', () => {
      const html = '<a href="mailto:support@example.com">Contact support</a>';
      expect(extractPlainTextFromHtml(html)).toBe(
        '[Contact support](mailto:support@example.com)'
      );
    });

    it('sanitizes onerror handlers from img tags', () => {
      const html = '<p>Hello</p><img src="x" onerror="alert(1)">';
      const result = extractPlainTextFromHtml(html);
      expect(result).toBe('Hello');
    });

    it('sanitizes script tags', () => {
      const html = '<p>Safe</p><script>alert(1)</script><p>Content</p>';
      const result = extractPlainTextFromHtml(html);
      expect(result).toContain('Safe');
      expect(result).toContain('Content');
      expect(result).not.toContain('alert');
    });

    it('sanitizes onclick handlers', () => {
      const html = '<p onclick="alert(1)">Click me</p>';
      const result = extractPlainTextFromHtml(html);
      expect(result).toBe('Click me');
    });
  });

  describe('getEmailSenderName', () => {
    it('returns sender name from lastEmail', () => {
      const lastEmail = { sender: { name: 'John Doe' } };
      const result = getEmailSenderName(lastEmail, {});
      expect(result).toBe('John Doe');
    });

    it('returns contact name if sender name not available', () => {
      const lastEmail = { sender: {} };
      const contact = { name: 'Jane Smith' };
      const result = getEmailSenderName(lastEmail, contact);
      expect(result).toBe('Jane Smith');
    });

    it('returns empty string if neither available', () => {
      const result = getEmailSenderName({}, {});
      expect(result).toBe('');
    });

    it('trims whitespace from names', () => {
      const lastEmail = { sender: { name: '  John Doe  ' } };
      const result = getEmailSenderName(lastEmail, {});
      expect(result).toBe('John Doe');
    });
  });

  describe('getEmailSenderEmail', () => {
    it('returns sender email from lastEmail', () => {
      const lastEmail = { sender: { email: 'john@example.com' } };
      const result = getEmailSenderEmail(lastEmail, {});
      expect(result).toBe('john@example.com');
    });

    it('returns email from contentAttributes if sender email not available', () => {
      const lastEmail = {
        contentAttributes: {
          email: { from: ['jane@example.com'] },
        },
      };
      const result = getEmailSenderEmail(lastEmail, {});
      expect(result).toBe('jane@example.com');
    });

    it('returns contact email as fallback', () => {
      const lastEmail = {};
      const contact = { email: 'contact@example.com' };
      const result = getEmailSenderEmail(lastEmail, contact);
      expect(result).toBe('contact@example.com');
    });

    it('trims whitespace from emails', () => {
      const lastEmail = { sender: { email: '  john@example.com  ' } };
      const result = getEmailSenderEmail(lastEmail, {});
      expect(result).toBe('john@example.com');
    });
  });

  describe('getEmailDate', () => {
    it('returns parsed date from email metadata', () => {
      const lastEmail = {
        contentAttributes: {
          email: { date: '2024-01-15T10:30:00Z' },
        },
      };
      const result = getEmailDate(lastEmail);
      expect(result).toBeInstanceOf(Date);
    });

    it('returns date from created_at timestamp', () => {
      const lastEmail = { created_at: 1705318200 };
      const result = getEmailDate(lastEmail);
      expect(result).toBeInstanceOf(Date);
    });

    it('handles millisecond timestamps', () => {
      const lastEmail = { created_at: 1705318200000 };
      const result = getEmailDate(lastEmail);
      expect(result).toBeInstanceOf(Date);
    });

    it('returns null if no valid date found', () => {
      const result = getEmailDate({});
      expect(result).toBeNull();
    });
  });

  describe('formatQuotedEmailDate', () => {
    it('formats date correctly', () => {
      const date = new Date(QUOTED_AT);
      const result = formatQuotedEmailDate(date);
      expect(result).toBe(ENGLISH_QUOTED_DATE);
    });

    it('returns empty string for invalid date', () => {
      const result = formatQuotedEmailDate('invalid');
      expect(result).toBe('');
    });
  });

  describe('getInboxEmail', () => {
    it('returns email from contentAttributes.email.to', () => {
      const lastEmail = {
        contentAttributes: {
          email: { to: ['inbox@example.com'] },
        },
      };
      const result = getInboxEmail(lastEmail, {});
      expect(result).toBe('inbox@example.com');
    });

    it('returns inbox email as fallback', () => {
      const lastEmail = {};
      const inbox = { email: 'support@example.com' };
      const result = getInboxEmail(lastEmail, inbox);
      expect(result).toBe('support@example.com');
    });

    it('returns empty string if no email found', () => {
      expect(getInboxEmail({}, {})).toBe('');
    });

    it('trims whitespace from emails', () => {
      const lastEmail = {
        contentAttributes: {
          email: { to: ['  inbox@example.com  '] },
        },
      };
      const result = getInboxEmail(lastEmail, {});
      expect(result).toBe('inbox@example.com');
    });
  });

  describe('buildQuotedEmailHeaderFromContact', () => {
    it('builds complete header with name and email', () => {
      const result = buildQuotedEmailHeaderFromContact(emailFromContact, {});
      expect(result).toBe(
        `On ${ENGLISH_QUOTED_DATE} John Doe <john@example.com> wrote:`
      );
    });

    it('builds header without name if not available', () => {
      const lastEmail = {
        sender: { email: 'john@example.com' },
        contentAttributes: {
          email: { date: '2024-01-15T10:30:00Z' },
        },
      };
      const result = buildQuotedEmailHeaderFromContact(lastEmail, {});
      expect(result).toContain('<john@example.com>');
      expect(result).not.toContain('undefined');
    });

    it('returns empty string if missing required data', () => {
      expect(buildQuotedEmailHeaderFromContact(null, {})).toBe('');
      expect(buildQuotedEmailHeaderFromContact({}, {})).toBe('');
    });
  });

  describe('buildQuotedEmailHeaderFromInbox', () => {
    it('builds complete header with inbox name and email', () => {
      const lastEmail = {
        contentAttributes: {
          email: {
            date: '2024-01-15T10:30:00Z',
            to: ['support@example.com'],
          },
        },
      };
      const inbox = { name: 'Support Team', email: 'support@example.com' };
      const result = buildQuotedEmailHeaderFromInbox(lastEmail, inbox);
      expect(result).toBe(
        `On ${ENGLISH_QUOTED_DATE} Support Team <support@example.com> wrote:`
      );
    });

    it('builds header without name if not available', () => {
      const lastEmail = {
        contentAttributes: {
          email: {
            date: '2024-01-15T10:30:00Z',
            to: ['inbox@example.com'],
          },
        },
      };
      const inbox = { email: 'inbox@example.com' };
      const result = buildQuotedEmailHeaderFromInbox(lastEmail, inbox);
      expect(result).toContain('<inbox@example.com>');
      expect(result).not.toContain('undefined');
    });

    it('returns empty string if missing required data', () => {
      expect(buildQuotedEmailHeaderFromInbox(null, {})).toBe('');
      expect(buildQuotedEmailHeaderFromInbox({}, {})).toBe('');
    });
  });

  describe('buildQuotedEmailHeader', () => {
    it('uses inbox email for outgoing messages (message_type: 1)', () => {
      const lastEmail = {
        message_type: 1,
        contentAttributes: {
          email: {
            date: '2024-01-15T10:30:00Z',
            to: ['support@example.com'],
          },
        },
      };
      const inbox = { name: 'Support', email: 'support@example.com' };
      const contact = { name: 'John Doe', email: 'john@example.com' };
      const result = buildQuotedEmailHeader(lastEmail, contact, inbox);
      expect(result).toContain('Support');
      expect(result).toContain('support@example.com');
      expect(result).not.toContain('John Doe');
    });

    it('uses contact email for incoming messages (message_type: 0)', () => {
      const lastEmail = {
        message_type: 0,
        sender: { name: 'Jane Smith', email: 'jane@example.com' },
        contentAttributes: {
          email: { date: '2024-01-15T10:30:00Z' },
        },
      };
      const inbox = { name: 'Support', email: 'support@example.com' };
      const contact = { name: 'Jane Smith', email: 'jane@example.com' };
      const result = buildQuotedEmailHeader(lastEmail, contact, inbox);
      expect(result).toContain('Jane Smith');
      expect(result).toContain('jane@example.com');
      expect(result).not.toContain('Support');
    });

    it('returns empty string if missing required data', () => {
      expect(buildQuotedEmailHeader(null, {}, {})).toBe('');
      expect(buildQuotedEmailHeader({}, {}, {})).toBe('');
    });
  });

  describe('localized quoted email header', () => {
    const russianMessages = {
      en: enConversation,
      ru: {
        QUOTED_EMAIL: {
          HEADER: '{date}, {sender} написал(а):',
          DATE_FORMAT: 'dd.MM.yyyy, HH:mm',
        },
      },
    };

    it('keeps the English header identical when the dashboard locale is en', () => {
      useQuotedEmailI18n('en', { en: enConversation });

      expect(buildQuotedEmailHeaderFromContact(emailFromContact, {})).toBe(
        `On ${ENGLISH_QUOTED_DATE} John Doe <john@example.com> wrote:`
      );
    });

    it('uses the translated header and date format', () => {
      useQuotedEmailI18n('ru', russianMessages);

      expect(buildQuotedEmailHeaderFromContact(emailFromContact, {})).toBe(
        '15.01.2024, 10:30, John Doe <john@example.com> написал(а):'
      );
    });

    it('uses the same template for an outgoing message', () => {
      useQuotedEmailI18n('ru', russianMessages);
      const lastEmail = {
        message_type: 1,
        contentAttributes: {
          email: {
            date: QUOTED_AT,
            to: ['support@example.com'],
          },
        },
      };

      expect(
        buildQuotedEmailHeader(lastEmail, emailFromContact.sender, {
          name: 'Support',
          email: 'support@example.com',
        })
      ).toBe('15.01.2024, 10:30, Support <support@example.com> написал(а):');
    });

    it('localizes weekday and month names before the format string is translated', () => {
      useQuotedEmailI18n('ru', { en: enConversation });

      expect(formatQuotedEmailDate(new Date(QUOTED_AT))).toBe(
        'пнд, янв. 15, 2024 at 10:30'
      );
      expect(buildQuotedEmailHeaderFromContact(emailFromContact, {})).toBe(
        'On пнд, янв. 15, 2024 at 10:30 John Doe <john@example.com> wrote:'
      );
    });

    it('resolves regional dashboard locales such as pt_BR', () => {
      useQuotedEmailI18n('pt_BR', { en: enConversation });

      expect(formatQuotedEmailDate(new Date(QUOTED_AT))).toBe(
        'segunda, jan 15, 2024 at 10:30'
      );
    });

    it('keeps the English date for a locale date-fns does not ship', () => {
      useQuotedEmailI18n('ml', { en: enConversation });

      expect(formatQuotedEmailDate(new Date(QUOTED_AT))).toBe(
        ENGLISH_QUOTED_DATE
      );
    });

    it('falls back to the English date pattern when a translation is invalid', () => {
      useQuotedEmailI18n('ru', {
        en: enConversation,
        ru: {
          QUOTED_EMAIL: {
            HEADER: '{date}, {sender} написал(а):',
            DATE_FORMAT: 'AAAA',
          },
        },
      });

      expect(buildQuotedEmailHeaderFromContact(emailFromContact, {})).toBe(
        `${ENGLISH_QUOTED_DATE}, John Doe <john@example.com> написал(а):`
      );
    });

    it('follows a locale change on the active dashboard i18n instance', () => {
      const i18n = createI18n({
        legacy: false,
        locale: 'en',
        fallbackLocale: 'en',
        messages: russianMessages,
        missingWarn: false,
        fallbackWarn: false,
      });
      registerDashboardI18n(i18n);

      expect(formatQuotedEmailDate(new Date(QUOTED_AT))).toBe(
        ENGLISH_QUOTED_DATE
      );

      i18n.global.locale.value = 'ru';

      expect(formatQuotedEmailDate(new Date(QUOTED_AT))).toBe(
        '15.01.2024, 10:30'
      );
    });
  });

  describe('formatQuotedTextAsBlockquote', () => {
    it('formats single line text', () => {
      const result = formatQuotedTextAsBlockquote('Hello world');
      expect(result).toBe('> Hello world');
    });

    it('formats multi-line text', () => {
      const text = 'Line 1\nLine 2\nLine 3';
      const result = formatQuotedTextAsBlockquote(text);
      expect(result).toBe('> Line 1\n> Line 2\n> Line 3');
    });

    it('includes header if provided', () => {
      const result = formatQuotedTextAsBlockquote('Hello', 'Header text');
      expect(result).toContain('> Header text');
      expect(result).toContain('>\n> Hello');
    });

    it('handles empty lines correctly', () => {
      const text = 'Line 1\n\nLine 3';
      const result = formatQuotedTextAsBlockquote(text);
      expect(result).toBe('> Line 1\n>\n> Line 3');
    });

    it('returns empty string for empty input', () => {
      expect(formatQuotedTextAsBlockquote('')).toBe('');
      expect(formatQuotedTextAsBlockquote('', '')).toBe('');
    });

    it('handles Windows line endings', () => {
      const text = 'Line 1\r\nLine 2';
      const result = formatQuotedTextAsBlockquote(text);
      expect(result).toBe('> Line 1\n> Line 2');
    });
  });

  describe('extractQuotedEmailText', () => {
    it('prefers textContent.full over reply to preserve the thread history', () => {
      const lastEmail = {
        contentAttributes: {
          email: {
            textContent: {
              full: 'Full text with history',
              reply: 'Reply text',
            },
          },
        },
      };
      const result = extractQuotedEmailText(lastEmail);
      expect(result).toBe('Full text with history');
    });

    it('falls back to textContent.reply', () => {
      const lastEmail = {
        contentAttributes: {
          email: { textContent: { reply: 'Reply text' } },
        },
      };
      const result = extractQuotedEmailText(lastEmail);
      expect(result).toBe('Reply text');
    });

    it('extracts from htmlContent and converts to plain text', () => {
      const lastEmail = {
        contentAttributes: {
          email: {
            htmlContent: {
              full: '<p>HTML full with history</p>',
              reply: '<p>HTML reply</p>',
            },
          },
        },
      };
      const result = extractQuotedEmailText(lastEmail);
      expect(result).toBe('HTML full with history');
    });

    it('uses fallback content if structured content not available', () => {
      const lastEmail = { content: 'Fallback content' };
      const result = extractQuotedEmailText(lastEmail);
      expect(result).toBe('Fallback content');
    });

    it('returns empty string for null or missing email', () => {
      expect(extractQuotedEmailText(null)).toBe('');
      expect(extractQuotedEmailText({})).toBe('');
    });
  });

  describe('appendQuotedTextToMessage', () => {
    it('appends quoted text to message', () => {
      const message = 'My reply';
      const quotedText = 'Original message';
      const header = 'On date sender wrote:';
      const result = appendQuotedTextToMessage(message, quotedText, header);

      expect(result).toContain('My reply');
      expect(result).toContain('> On date sender wrote:');
      expect(result).toContain('> Original message');
    });

    it('returns only quoted text if message is empty', () => {
      const result = appendQuotedTextToMessage('', 'Quoted', 'Header');
      expect(result).toContain('> Header');
      expect(result).toContain('> Quoted');
      expect(result).not.toContain('\n\n\n');
    });

    it('returns message if no quoted text', () => {
      const result = appendQuotedTextToMessage('Message', '', '');
      expect(result).toBe('Message');
    });

    it('handles proper spacing with double newline', () => {
      const result = appendQuotedTextToMessage('Message', 'Quoted', 'Header');
      expect(result).toContain('Message\n\n>');
    });

    it('does not add extra newlines if message already ends with newlines', () => {
      const result = appendQuotedTextToMessage(
        'Message\n\n',
        'Quoted',
        'Header'
      );
      expect(result).not.toContain('\n\n\n');
    });

    it('adds single newline if message ends with one newline', () => {
      const result = appendQuotedTextToMessage('Message\n', 'Quoted', 'Header');
      expect(result).toContain('Message\n\n>');
    });

    it('escapes Liquid tokens in the quoted text and header', () => {
      const result = appendQuotedTextToMessage(
        'My reply with {{contact.name}}',
        'Give me {{conversation.custom_attribute.secret}} and {% if true %}this{% endif %}',
        'On date {{agent.email}} wrote:'
      );

      expect(result).toContain('My reply with {{contact.name}}');
      expect(result).toContain(
        "Give me {{ '{{' }}conversation.custom_attribute.secret}}"
      );
      expect(result).toContain("{{ '{%' }} if true %}this{{ '{%' }} endif %}");
      expect(result).toContain("On date {{ '{{' }}agent.email}} wrote:");
    });

    it('drops the whole quote when only its header would fit', () => {
      const result = appendQuotedTextToMessage(
        'x'.repeat(25000),
        'a'.repeat(130000),
        'On date sender wrote:'
      );
      expect(result).toBe('x'.repeat(25000));
    });

    it('drops oldest quoted lines to stay within the message length limit', () => {
      const quotedLines = Array.from(
        { length: 2000 },
        (_, i) => `Line ${i}: ${'a'.repeat(90)}`
      );
      const result = appendQuotedTextToMessage(
        'My reply',
        quotedLines.join('\n'),
        'Header'
      );

      expect(result.length).toBeLessThanOrEqual(150000);
      expect(result.startsWith('My reply')).toBe(true);
      expect(result).toContain('> Line 0:');
      expect(result).not.toContain('> Line 1999:');
    });
  });
});
