// Square-pixel decorations for the slides, from a seeded random sequence so
// every render, and the shared image, places the same pixels.

const SEED_MODULUS = 2147483647;
const SEED_MULTIPLIER = 16807;

const seededRandom = seed => {
  let state = seed;
  return () => {
    state = (state * SEED_MULTIPLIER) % SEED_MODULUS;
    return state / SEED_MODULUS;
  };
};

// The pixel cluster in a slide's top corner, as drawn on a 1280 x 720 slide:
// solid at the corner and thinning out along both edges.
const CORNER_SLIDE = { width: 1280, height: 720 };
export const CORNER_BOX = { width: 480, height: 320, cell: 20 };
const CORNER_GAP = 2;
const CORNER_SEED = 3561;

export const cornerPixels = () => {
  const random = seededRandom(CORNER_SEED);
  const { width, height, cell } = CORNER_BOX;
  const columns = Math.ceil(width / cell);
  const rows = Math.ceil(height / cell);
  const slideColumns = CORNER_SLIDE.width / cell;
  const slideRows = CORNER_SLIDE.height / cell;
  const pixels = [];

  for (let row = 0; row < rows; row += 1) {
    for (let column = 0; column < columns; column += 1) {
      const fromCorner = Math.hypot(
        ((columns - 1 - column) / slideColumns) * 1.6,
        (row / slideRows) * 1.9
      );
      const density = 1 - fromCorner * 2.2 + (random() - 0.5) * 0.5;
      if (density >= 0.12) {
        let opacity = 0.2;
        if (density > 0.7) opacity = 1;
        else if (density > 0.45) opacity = 0.65;
        else if (density > 0.25) opacity = 0.4;
        pixels.push({
          x: column * cell + CORNER_GAP / 2,
          y: row * cell + CORNER_GAP / 2,
          size: cell - CORNER_GAP,
          opacity,
        });
      }
    }
  }
  return pixels;
};

// Confetti for the summary: a ring of pixels around Captain that thins out
// away from it. Coordinates are in Captain's own drawing (see
// CaptainCharacter), centered on its body, and stop short of the speech
// bubble on the right and the footer below.
const CONFETTI = {
  centerX: 120,
  centerY: 115,
  innerRadius: 157,
  outerRadius: 344,
  cell: 21,
  size: 12.5,
  maxRight: 132,
  maxBelow: 99,
  density: 0.42,
  seed: 97,
  tones: 5,
};

export const confettiPixels = () => {
  const random = seededRandom(CONFETTI.seed);
  const { centerX, centerY, innerRadius, outerRadius, cell, size } = CONFETTI;
  const offset = (cell - size) / 2;
  const pixels = [];

  for (let y = -outerRadius; y <= CONFETTI.maxBelow; y += cell) {
    for (let x = -outerRadius; x <= CONFETTI.maxRight; x += cell) {
      const distance = Math.hypot(x + cell / 2, y + cell / 2);
      const isInRing = distance >= innerRadius && distance <= outerRadius;
      if (isInRing) {
        const closeness =
          1 - (distance - innerRadius) / (outerRadius - innerRadius);
        if (random() <= closeness * closeness * CONFETTI.density) {
          pixels.push({
            x: centerX + x + offset,
            y: centerY + y + offset,
            size,
            opacity: 0.55 + 0.45 * closeness,
            tone: Math.floor(random() * CONFETTI.tones),
          });
        }
      }
    }
  }
  return pixels;
};
