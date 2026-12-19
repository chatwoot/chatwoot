export const labelSanitizePattern = /[^a-zA-Z0-9_-]/g;
export const spacesPattern = /\s+/g;
const pixelValuePattern = /^(\d+)px$/;
const MAX_PIXEL_VALUE = 2000;

/**
 * Sanitizes a label by removing unwanted characters and replacing spaces with hyphens.
 *
 * @param {string | undefined | null} label - The label to sanitize.
 * @returns {string} The sanitized label.
 *
 * @example
 * const label = 'My Label 123';
 * const sanitizedLabel = sanitizeLabel(label); // 'my-label-123'
 */
export const sanitizeLabel = (label = '') => {
  if (!label) return '';

  return label
    .trim()
    .toLowerCase()
    .replace(spacesPattern, '-')
    .replace(labelSanitizePattern, '');
};

// Only a bounded `<digits>px` value is returned, so a decoded URL param can't
// inject CSS into an inline style. Mirrors BaseMarkdownRenderer#sanitize_pixel_value.
export const sanitizePixelValue = value => {
  const match = pixelValuePattern.exec(value || '');
  if (!match) return null;
  const px = Number(match[1]);
  return px >= 1 && px <= MAX_PIXEL_VALUE ? `${px}px` : null;
};
