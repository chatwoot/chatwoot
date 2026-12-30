import { useMessageFormatter } from '../useMessageFormatter';

describe('useMessageFormatter', () => {
  let messageFormatter;

  beforeEach(() => {
    messageFormatter = useMessageFormatter();
  });

  describe('formatMessage', () => {
    it('should format a regular message correctly', () => {
      const message = 'This is a [test](https://example.com) message';
      const result = messageFormatter.formatMessage(message, false, false);
      expect(result).toContain('<a href="https://example.com"');
      expect(result).toContain('class="link"');
    });

    it('should format a tweet correctly', () => {
      const message = '@user #hashtag';
      const result = messageFormatter.formatMessage(message, true, false);
      expect(result).toContain('<a href="http://twitter.com/user"');
      expect(result).toContain('<a href="https://twitter.com/hashtag/hashtag"');
    });

    it('should not format mentions and hashtags for private notes', () => {
      const message = '@user #hashtag';
      const result = messageFormatter.formatMessage(message, false, true);
      expect(result).not.toContain('<a href="http://twitter.com/user"');
      expect(result).not.toContain(
        '<a href="https://twitter.com/hashtag/hashtag"'
      );
    });

    it('should disable link formatting when linkify is false', () => {
      const message = 'Check https://example.com and {{user.id}}';
      const result = messageFormatter.formatMessage(
        message,
        false,
        false,
        false
      );
      expect(result).not.toContain('<a href="https://example.com"');
      expect(result).toContain('{{user.id}}');
    });
  });

  describe('truncateMessage', () => {
    it('should not truncate short messages', () => {
      const message = 'Short message';
      const result = messageFormatter.truncateMessage(message);
      expect(result).toBe(message);
    });

    it('should truncate long messages', () => {
      const message = 'A'.repeat(150);
      const result = messageFormatter.truncateMessage(message);
      expect(result.length).toBe(100);
      expect(result.endsWith('...')).toBe(true);
    });
  });

  describe('normalizeForSearch', () => {
    it('should strip accents and keep the case', () => {
      expect(messageFormatter.normalizeForSearch('Olá olaMundo')).toBe(
        'Ola olaMundo'
      );
    });
  });

  describe('highlightContent', () => {
    it('should highlight search term in content', () => {
      const content = 'This is a test message';
      const searchTerm = 'test';
      const highlightClass = 'highlight';
      const result = messageFormatter.highlightContent(
        content,
        searchTerm,
        highlightClass
      );
      expect(result.trim()).toBe(
        'This is a <span class="highlight">test</span> message'
      );
    });

    it('should handle special characters in search term', () => {
      const content = 'This (message) contains [special] characters';
      const searchTerm = '(message)';
      const highlightClass = 'highlight';
      const result = messageFormatter.highlightContent(
        content,
        searchTerm,
        highlightClass
      );
      expect(result.trim()).toBe(
        'This <span class="highlight">(message)</span> contains [special] characters'
      );
    });

    it.each([
      [
        'Olá, tudo bem? OLA',
        '<span class="highlight">Olá</span>, tudo bem? <span class="highlight">OLA</span>',
      ],
      ['Cafe\u0301 Ola', 'Caf\u00e9 <span class="highlight">Ola</span>'],
      // An accent with no combined form shifts the indexes, so nothing is highlighted
      ['g\u0303 ola', 'g\u0303 ola'],
    ])('should ignore accents in "%s"', (content, expected) => {
      const result = messageFormatter.highlightContent(
        content,
        'ola',
        'highlight'
      );
      expect(result.trim()).toBe(expected);
    });

    it.each([
      ['تلفن', '\u2066\u202d+98 21 8877 6655\u202c\u2069 <b>تلفن</b>'],
      ['8877', '\u2066\u202d+98 21 <b>8877</b> 6655\u202c\u2069 تلفن'],
      ['6655 تلفن', '\u2066\u202d+98 21 8877 <b>6655\u202c\u2069 تلفن</b>'],
    ])('should keep numbers in reading order around "%s"', (term, expected) => {
      const result = messageFormatter.highlightContent(
        '+98 21 8877 6655 تلفن',
        term,
        'highlight'
      );
      expect(result.trim()).toBe(
        expected
          .replace('<b>', '<span class="highlight">')
          .replace('</b>', '</span>')
      );
    });

    // A lone accent is nothing to search for either
    it.each(['', '\u0301'])('should highlight nothing for "%s"', term => {
      const result = messageFormatter.highlightContent(
        'R&D 021 8877 6655 تلفن',
        term,
        'highlight'
      );
      expect(result.trim()).toBe(
        'R&amp;D \u2066\u202d021 8877 6655\u202c\u2069 تلفن'
      );
    });

    it('should escape markup in content and search term', () => {
      const result = messageFormatter.highlightContent(
        'Jane &lt;img src=x&gt; & Co',
        '& Co',
        'highlight'
      );
      expect(result.trim()).toBe(
        'Jane &lt;img src=x&gt; <span class="highlight">&amp; Co</span>'
      );
    });
  });
});
