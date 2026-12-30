import MessageFormatter from '../helpers/MessageFormatter';
import { escapeHtml } from '../helpers/HTMLSanitizer';
import { DIRECTION_CHARACTERS, isolateNumbers } from '../helpers/bidiNumbers';

/**
 * A composable providing utility functions for message formatting.
 *
 * @returns {Object} A set of functions for message formatting.
 */
export const useMessageFormatter = () => {
  /**
   * Formats a message based on specified conditions.
   *
   * @param {string} message - The message to be formatted.
   * @param {boolean} isATweet - Whether the message is a tweet.
   * @param {boolean} isAPrivateNote - Whether the message is a private note.
   * @returns {string} - The formatted message.
   */
  // TODO: ref:https://github.com/chatwoot/chatwoot/pull/10725#discussion_r1925300874
  const formatMessage = (message, isATweet, isAPrivateNote, linkify) => {
    const messageFormatter = new MessageFormatter(
      message,
      isATweet,
      isAPrivateNote,
      linkify
    );
    return messageFormatter.formattedMessage;
  };

  /**
   * Converts a message to plain text.
   *
   * @param {string} message - The message to be converted.
   * @param {boolean} isATweet - Whether the message is a tweet.
   * @returns {string} - The plain text message.
   */
  const getPlainText = (message, isATweet) => {
    const messageFormatter = new MessageFormatter(message, isATweet);
    return messageFormatter.plainText;
  };

  /**
   * Truncates a description to a maximum length of 100 characters.
   *
   * @param {string} [description=''] - The description to be truncated.
   * @returns {string} - The truncated description.
   */
  const truncateMessage = (description = '') => {
    if (description.length < 100) {
      return description;
    }

    return `${description.slice(0, 97)}...`;
  };

  /**
   * Strips accents but keeps the case, which Pico Search uses to find word starts.
   * NFC input keeps its length, so indexes carry over.
   *
   * @param {string} text - The text to normalize.
   * @returns {string} - The normalized text.
   */
  const normalizeForSearch = text =>
    text
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .normalize('NFC');

  /**
   * Highlights occurrences of a search term within given content.
   *
   * @param {string} [content=''] - The content in which to search.
   * @param {string} [searchTerm=''] - The term to search for.
   * @param {string} [highlightClass=''] - The CSS class to apply to the highlighted term.
   * @returns {string} - The content with highlighted terms.
   */
  const highlightContent = (
    content = '',
    searchTerm = '',
    highlightClass = ''
  ) => {
    // Isolated before it is cut into parts, which may have no RTL text left in them
    const plainTextContent = isolateNumbers(
      getPlainText(content).normalize('NFC')
    );
    const normalizedContent = normalizeForSearch(plainTextContent);
    const term = normalizeForSearch(searchTerm);
    // An empty term would match at every position. Accents NFC can't combine (like "g\u0303")
    // shorten the text, so its indexes would be off
    if (!term || normalizedContent.length !== plainTextContent.length) {
      return escapeHtml(plainTextContent);
    }

    // https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Regular_Expressions#escaping
    const escapedTerm = [...term]
      .map(character => character.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
      .join(`${DIRECTION_CHARACTERS}*`);
    const regex = new RegExp(escapedTerm, 'gi');
    const cuts = [...normalizedContent.matchAll(regex)].flatMap(match => [
      match.index,
      match.index + match[0].length,
    ]);

    // Odd parts are the matches, sliced from the original so they keep their accents
    return [0, ...cuts]
      .map((start, index) => {
        const part = escapeHtml(plainTextContent.slice(start, cuts[index]));
        return index % 2
          ? `<span class="${highlightClass}">${part}</span>`
          : part;
      })
      .join('');
  };

  return {
    formatMessage,
    getPlainText,
    truncateMessage,
    normalizeForSearch,
    highlightContent,
  };
};
