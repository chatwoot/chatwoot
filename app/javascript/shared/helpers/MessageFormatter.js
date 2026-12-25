import MarkdownIt from 'markdown-it';
import mila from 'markdown-it-link-attributes';
import mentionPlugin from './markdownIt/link';
import linkifyHardBreakPlugin from './markdownIt/linkifyHardBreak';
import { sanitizePixelValue } from './sanitizeData';

const parseImageUrl = src => {
  try {
    return new URL(src, window.location.href);
  } catch {
    return null;
  }
};

const setImageSizing = inlineToken => {
  const imgSrc = inlineToken.attrGet('src');
  if (!imgSrc) return;
  const url = parseImageUrl(imgSrc);
  if (!url) return;
  const width = sanitizePixelValue(url.searchParams.get('cw_image_width'));
  if (width) {
    inlineToken.attrSet(
      'style',
      `width: ${width}; max-width: 100%; height: auto;`
    );
    return;
  }
  const rawHeight = url.searchParams.get('cw_image_height');
  const height = rawHeight === 'auto' ? 'auto' : sanitizePixelValue(rawHeight);
  if (height) inlineToken.attrSet('style', `height: ${height};`);
};

const processInlineToken = blockToken => {
  blockToken.children.forEach(inlineToken => {
    if (inlineToken.type === 'image') {
      setImageSizing(inlineToken);
    }
  });
};

const imgResizeManager = md => {
  // If the image URL carries a cw_image_width or cw_image_height query param,
  // add an inline style attribute so the rendered <img> respects the agent's
  // resize choice. Width takes precedence (HC drag-resize); height is kept for
  // legacy messages and the message-signature use case.
  md.core.ruler.after('inline', 'add-image-sizing', state => {
    state.tokens.forEach(blockToken => {
      if (blockToken.type === 'inline') {
        processInlineToken(blockToken);
      }
    });
  });
};

const bareUrlHardBreaks = md => {
  md.inline.ruler.before('linkify', 'bare-url-hard-break', (state, silent) => {
    if (
      silent ||
      !md.options.linkify ||
      state.linkLevel > 0 ||
      !/(?:^|[^\w])https?$/.test(state.pending)
    ) {
      return false;
    }
    const match = state.src.slice(state.pos).match(/^:\/\/[^\s\\]+\\(?=\n)/);
    if (match) {
      const index = state.pos + match[0].length - 1;
      state.src = `${state.src.slice(0, index)} ${state.src.slice(index)}`;
      state.posMax += 1;
    }
    return false;
  });
};

// Empty table cells collapse to zero height; fill them with an nbsp like the email renderer.
const fillEmptyTableCells = md => {
  md.core.ruler.after('inline', 'fill-empty-table-cells', state => {
    state.tokens.forEach((token, index) => {
      if (token.type !== 'th_open' && token.type !== 'td_open') return;
      const inline = state.tokens[index + 1];
      if (inline.children.length) return;
      const nbsp = new state.Token('text', '', 0);
      nbsp.content = '\u00a0';
      inline.children.push(nbsp);
    });
  });
};

// Help center articles write a list inside a table cell as bare <ul>, <ol> and
// <li> tags. Runs before `text_join`, so an escaped `\<ul>` stays text.
const ESCAPED_LIST_TAG = /&lt;(\/?(?:ul|ol|li))&gt;/g;
const tableCellLists = md => {
  md.core.ruler.before('text_join', 'table-cell-lists', state => {
    state.tokens.forEach((token, index) => {
      const opener = state.tokens[index - 1]?.type;
      if (opener !== 'th_open' && opener !== 'td_open') return;
      token.children.forEach(child => {
        if (child.type !== 'text') return;
        child.type = 'html_inline';
        // The space keeps words apart when the result is read as plain text.
        child.content = md.utils
          .escapeHtml(child.content)
          .replace(ESCAPED_LIST_TAG, ' <$1>');
      });
    });
  });
};

const createMarkdownInstance = (linkify = true) => {
  return MarkdownIt({
    html: false,
    xhtmlOut: true,
    breaks: true,
    langPrefix: 'language-',
    linkify,
    typographer: true,
    quotes: '\u201c\u201d\u2018\u2019',
    maxNesting: 20,
  })
    .disable(['lheading'])
    .use(bareUrlHardBreaks)
    .use(mentionPlugin)
    .use(imgResizeManager)
    .use(fillEmptyTableCells)
    .use(linkifyHardBreakPlugin)
    .use(mila, {
      attrs: {
        class: 'link',
        rel: 'noreferrer noopener nofollow',
        target: '_blank',
      },
    });
};

// Help center article tables persist column widths as an internal
// `<!--cw-colwidths:...-->` comment before the table. It exists only for the
// editor's markdown round-trip and must never surface as text — markdown-it runs
// with `html: false`, which would otherwise escape it into a visible comment in
// rendered/plain output (e.g. dashboard search snippets). Strip the whole marker
// line, including any blockquote prefix, so a quoted table's `>` prefixes don't
// collapse together and break table parsing.
const COLWIDTHS_MARKER_REGEX =
  /^[ \t>]*<!--cw-colwidths:[\d,]+-->[ \t]*\r?\n?/gm;

const TWITTER_USERNAME_REGEX = /(^|[^@\w])@(\w{1,15})\b/g;
const TWITTER_USERNAME_REPLACEMENT = '$1[@$2](http://twitter.com/$2)';
const TWITTER_HASH_REGEX = /(^|\s)#(\w+)/g;
const TWITTER_HASH_REPLACEMENT = '$1[#$2](https://twitter.com/hashtag/$2)';

class MessageFormatter {
  constructor(
    message,
    isATweet = false,
    isAPrivateNote = false,
    linkify = true
  ) {
    this.message = (message || '').replace(COLWIDTHS_MARKER_REGEX, '');
    this.isAPrivateNote = isAPrivateNote;
    this.isATweet = isATweet;
    this.linkify = linkify;
    this.md = createMarkdownInstance(linkify);
  }

  formatMessage() {
    let updatedMessage = this.message;
    if (this.isATweet && !this.isAPrivateNote) {
      updatedMessage = updatedMessage.replace(
        TWITTER_USERNAME_REGEX,
        TWITTER_USERNAME_REPLACEMENT
      );
      updatedMessage = updatedMessage.replace(
        TWITTER_HASH_REGEX,
        TWITTER_HASH_REPLACEMENT
      );
    }
    return this.md.render(updatedMessage);
  }

  disableImageRendering() {
    this.md.disable(['add-image-sizing']);
    this.md.renderer.rules.image = () => '';
  }

  renderTableCellLists() {
    this.md.use(tableCellLists);
  }

  get formattedMessage() {
    return this.formatMessage();
  }

  get plainText() {
    const strippedOutHtml = new DOMParser().parseFromString(
      this.formattedMessage,
      'text/html'
    );
    return strippedOutHtml.body.textContent || '';
  }
}

export default MessageFormatter;
