import { buildMessageSchema } from '@chatwoot/prosemirror-schema';
import { getFileInfo, getMaxUploadSizeByChannel } from '@chatwoot/utils';
import { MARKDOWN_PATTERNS } from 'dashboard/constants/editor';
import {
  getEffectiveChannelType,
  getFormattingForEditor,
  stripUnsupportedFormatting,
} from 'dashboard/helper/editorHelper';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import {
  checkFileSizeLimit,
  isFileTypeAllowedForChannel,
} from 'shared/helpers/FileHelper';

export const VISIBILITY = {
  PERSONAL: 'personal',
  SHARED: 'shared',
};

export const CHANGE_TYPES = {
  BOLD: 'bold',
  ITALIC: 'italic',
  CODE: 'code',
  STRIKETHROUGH: 'strikethrough',
  QUOTE: 'quote',
  LINK: 'link',
  LIST: 'list',
  IMAGE_MOVED: 'imageMoved',
  IMAGE_ATTACHED: 'imageAttached',
  IMAGE_BLOCKED: 'imageBlocked',
  FILE_SEPARATE: 'fileSeparate',
  FILE_BLOCKED: 'fileBlocked',
};

const FORMATTING_CHANGES = {
  strong: CHANGE_TYPES.BOLD,
  em: CHANGE_TYPES.ITALIC,
  code: CHANGE_TYPES.CODE,
  codeBlock: CHANGE_TYPES.CODE,
  strike: CHANGE_TYPES.STRIKETHROUGH,
  blockquote: CHANGE_TYPES.QUOTE,
  link: CHANGE_TYPES.LINK,
  bulletList: CHANGE_TYPES.LIST,
  orderedList: CHANGE_TYPES.LIST,
};

// No images in the text, but the files still go out in the same message
const SINGLE_MESSAGE_CHANNELS = [
  INBOX_TYPES.API,
  INBOX_TYPES.SMS,
  INBOX_TYPES.TWILIO,
];

const IMAGE_MARKDOWN = /!\[[^\]]*\]\(([^)\s]+)[^)]*\)/g;
// An uploaded image's URL carries the signed id of its blob
const BLOB_URL =
  /\/rails\/active_storage\/blobs\/(?:redirect|proxy)\/([^/]+)\//;

// Shaped like canned response files, so a channel that can't show an image in
// the text can take it as an attachment.
const getInlineImages = content =>
  Array.from(content.matchAll(IMAGE_MARKDOWN), ([, url]) => {
    const { name, type } = getFileInfo(url);
    return {
      signed_id: url.match(BLOB_URL)?.[1],
      filename: name,
      content_type: `image/${type === 'jpg' ? 'jpeg' : type}`,
      file_url: url,
    };
  });

const hasFormatting = (content, type) =>
  MARKDOWN_PATTERNS.find(format => format.type === type).patterns.some(
    ({ pattern }) => content.search(pattern) !== -1
  );

const canSendFile = (file, channel) => {
  if (!file.signed_id) return false;

  const upload = {
    name: file.filename,
    type: file.content_type,
    size: file.byte_size,
  };
  if (!isFileTypeAllowedForChannel(upload, channel)) return false;
  // An image written into the message has no known size
  if (!upload.size) return true;

  const maxSize = getMaxUploadSizeByChannel({ ...channel, mime: upload.type });
  return checkFileSizeLimit(upload, maxSize);
};

const getChannelFormatting = channel => {
  const channelType = getEffectiveChannelType(
    channel.channelType,
    channel.medium
  );
  const { marks, nodes } = getFormattingForEditor(channelType);
  const supported = [...marks, ...nodes];

  return {
    channelType,
    marks,
    nodes,
    supported,
    isRichChannel: supported.includes('image'),
  };
};

const uniqueBySignedId = files =>
  files.filter(
    (file, index) =>
      files.findIndex(item => item.signed_id === file.signed_id) === index
  );

export const getCannedAttachments = ({ content, files = [] }, channel) => {
  const { isRichChannel } = getChannelFormatting(channel);
  const images = isRichChannel ? [] : getInlineImages(content);
  const sentImages = images.filter(image => canSendFile(image, channel));
  const sentFiles = files.filter(file => canSendFile(file, channel));

  return {
    images,
    sentImages,
    sentFiles,
    blockedFiles: files.filter(file => !sentFiles.includes(file)),
    attachments: uniqueBySignedId([...sentImages, ...sentFiles]),
  };
};

export const adaptCannedResponse = (response, channel) => {
  const { content } = response;
  const { channelType, marks, nodes, supported, isRichChannel } =
    getChannelFormatting(channel);
  const sendsFilesSeparately =
    !isRichChannel && !SINGLE_MESSAGE_CHANNELS.includes(channelType);
  const { images, sentImages, sentFiles, blockedFiles, attachments } =
    getCannedAttachments(response, channel);

  // An image's markdown also reads as a link, so formatting is looked for in
  // the text around the images.
  const text = content.replace(IMAGE_MARKDOWN, '');
  const droppedFormatting = Object.keys(FORMATTING_CHANGES).filter(
    type => !supported.includes(type) && hasFormatting(text, type)
  );
  const changes = Array.from(
    new Set(droppedFormatting.map(type => FORMATTING_CHANGES[type])),
    type => ({ type })
  );

  if (sentImages.length) {
    changes.push({
      type: sendsFilesSeparately
        ? CHANGE_TYPES.IMAGE_MOVED
        : CHANGE_TYPES.IMAGE_ATTACHED,
    });
  }
  if (sentImages.length < images.length) {
    changes.push({ type: CHANGE_TYPES.IMAGE_BLOCKED });
  }
  if (sentFiles.length && sendsFilesSeparately) {
    changes.push({ type: CHANGE_TYPES.FILE_SEPARATE });
  }
  blockedFiles.forEach(file => {
    changes.push({ type: CHANGE_TYPES.FILE_BLOCKED, name: file.filename });
  });

  return {
    content: stripUnsupportedFormatting(
      content,
      buildMessageSchema(marks, nodes)
    ),
    attachments,
    changes,
  };
};
