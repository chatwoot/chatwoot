import {
  getContrast,
  hsla,
  mix,
  parseToHsla,
  readableColorIsBlack,
} from 'color2k';

const MIN_CONTRAST = 3;
const TARGET_CONTRAST = 4.5;
const MIX_STEPS = 20;
const WHITE = '#fff';
const BLACK = '#000';
const TRANSPARENT = 'rgba(0, 0, 0, 0)';
const BACKGROUND_IMAGE = /url\(|gradient\(/;
const OPAQUE_COLOR = /^rgb\(/;
const UNKNOWN_BACKGROUND = 'unknown';

const flipDarkText = color => {
  const [hue, saturation, lightness, alpha] = parseToHsla(color);
  if (lightness >= 0.5) return color;
  return hsla(hue, saturation, 1 - lightness, alpha);
};

export const readableTextColor = (color, surface) => {
  if (getContrast(color, surface) >= MIN_CONTRAST) return color;

  const isDarkSurface = !readableColorIsBlack(surface);
  const readablePole = isDarkSurface ? WHITE : BLACK;
  const startColor = isDarkSurface ? flipDarkText(color) : color;
  let readable = startColor;

  for (
    let step = 1;
    step <= MIX_STEPS && getContrast(readable, surface) < TARGET_CONTRAST;
    step += 1
  ) {
    readable = mix(startColor, readablePole, step / MIX_STEPS);
  }

  return readable;
};

const readableOnEmailBackground = (color, themeColor, background) => {
  if (color !== themeColor || background === UNKNOWN_BACKGROUND) return color;
  if (getContrast(color, background) >= MIN_CONTRAST) return color;
  return readableColorIsBlack(background) ? BLACK : WHITE;
};

const surfaceBehind = element => {
  let node = element;
  while (node && getComputedStyle(node).backgroundColor === TRANSPARENT) {
    node = node.parentElement;
  }
  return node && getComputedStyle(node).backgroundColor;
};

const backgroundSetBy = element => {
  const { backgroundColor, backgroundImage } = getComputedStyle(element);
  if (BACKGROUND_IMAGE.test(backgroundImage)) return UNKNOWN_BACKGROUND;
  if (backgroundColor === TRANSPARENT) return null;
  return OPAQUE_COLOR.test(backgroundColor)
    ? backgroundColor
    : UNKNOWN_BACKGROUND;
};

const textElementsIn = root => {
  const elements = new Set();
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  while (walker.nextNode()) {
    const textNode = walker.currentNode;
    if (textNode.nodeValue.trim()) elements.add(textNode.parentElement);
  }
  return elements;
};

const emailBackgroundsIn = root => {
  const backgrounds = new Map();
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT);
  while (walker.nextNode()) {
    const element = walker.currentNode;
    const background =
      backgroundSetBy(element) || backgrounds.get(element.parentElement);
    if (background) backgrounds.set(element, background);
  }
  return backgrounds;
};

const writeColor = (color, element) => {
  element.style.setProperty('color', color, 'important');
};

export const makeTextReadable = root => {
  const surface = surfaceBehind(root);
  if (!surface) return;

  const themeColor = getComputedStyle(root).color;
  const emailBackgrounds = emailBackgroundsIn(root);
  const readableBySent = new Map();
  const readableColors = new Map();
  const sentColors = new Map();
  textElementsIn(root).forEach(element => {
    const { color } = getComputedStyle(element);
    if (!color.startsWith('rgb')) return;

    const emailBackground = emailBackgrounds.get(element);
    const sent = `${color} on ${emailBackground}`;
    if (!readableBySent.has(sent)) {
      readableBySent.set(
        sent,
        emailBackground
          ? readableOnEmailBackground(color, themeColor, emailBackground)
          : readableTextColor(color, surface)
      );
    }

    const readable = readableBySent.get(sent);
    if (readable === color) sentColors.set(element, color);
    else readableColors.set(element, readable);
  });
  if (!readableColors.size) return;

  readableColors.forEach(writeColor);
  sentColors.forEach((color, element) => {
    if (getComputedStyle(element).color !== color) writeColor(color, element);
  });
};
