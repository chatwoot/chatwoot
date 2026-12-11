import { getContrast } from 'color2k';
import {
  makeTextReadable,
  readableTextColor,
} from 'dashboard/helper/emailTextContrast';

const DARK_SURFACE = 'rgb(39, 42, 45)';
const LIGHT_SURFACE = 'rgb(232, 232, 236)';
const DARK_THEME_TEXT = 'rgb(237, 238, 240)';
const LIGHT_THEME_TEXT = 'rgb(28, 32, 36)';

describe('readableTextColor', () => {
  it('keeps a colour that is already readable', () => {
    expect(readableTextColor('rgb(237, 238, 240)', DARK_SURFACE)).toBe(
      'rgb(237, 238, 240)'
    );
    expect(readableTextColor('rgb(43, 47, 111)', LIGHT_SURFACE)).toBe(
      'rgb(43, 47, 111)'
    );
    expect(readableTextColor('rgb(255, 0, 0)', DARK_SURFACE)).toBe(
      'rgb(255, 0, 0)'
    );
  });

  it('flips the lightness of dark text on a dark surface and keeps the hue', () => {
    expect(readableTextColor('rgb(43, 47, 111)', DARK_SURFACE)).toBe(
      'hsla(236, 44%, 70%, 1)'
    );
    expect(readableTextColor('rgb(33, 33, 33)', DARK_SURFACE)).toBe(
      'hsla(0, 0%, 87%, 1)'
    );
    expect(readableTextColor('rgb(0, 0, 0)', DARK_SURFACE)).toBe(
      'hsla(0, 0%, 100%, 1)'
    );
  });

  it('lightens a colour on a dark surface until it is comfortable to read', () => {
    expect(readableTextColor('rgb(0, 0, 255)', DARK_SURFACE)).toBe(
      'rgba(140, 140, 255, 1)'
    );
    expect(readableTextColor('rgb(17, 85, 204)', DARK_SURFACE)).toBe(
      'rgba(93, 147, 242, 1)'
    );
  });

  it('darkens faint text on a light surface until it is comfortable to read', () => {
    expect(readableTextColor('rgb(153, 153, 153)', LIGHT_SURFACE)).toBe(
      'rgba(99, 99, 99, 1)'
    );
    expect(readableTextColor('rgb(255, 255, 255)', LIGHT_SURFACE)).toBe(
      'rgba(102, 102, 102, 1)'
    );
  });

  it('darkens tinted near-white text without inventing a strong colour', () => {
    expect(readableTextColor('rgb(254, 244, 234)', LIGHT_SURFACE)).toBe(
      'rgba(102, 98, 94, 1)'
    );
  });

  it('goes all the way to black or white when nothing in between is readable', () => {
    expect(readableTextColor('rgb(187, 187, 187)', 'rgb(119, 119, 119)')).toBe(
      'rgba(0, 0, 0, 1)'
    );
  });

  it('reaches a comfortable contrast whenever it changes a colour', () => {
    const unreadableColors = {
      [DARK_SURFACE]: ['rgb(0, 0, 0)', 'rgb(0, 0, 255)', 'rgb(128, 0, 0)'],
      [LIGHT_SURFACE]: [
        'rgb(255, 255, 255)',
        'rgb(255, 255, 0)',
        'rgb(0, 255, 255)',
      ],
    };

    Object.entries(unreadableColors).forEach(([surface, colors]) => {
      colors.forEach(color => {
        const readable = readableTextColor(color, surface);

        expect(getContrast(readable, surface)).toBeGreaterThanOrEqual(4.5);
      });
    });
  });

  it('keeps transparent text transparent', () => {
    expect(readableTextColor('rgba(0, 0, 0, 0)', DARK_SURFACE)).toBe(
      'hsla(0, 0%, 100%, 0)'
    );
  });
});

describe('makeTextReadable', () => {
  const render = (
    html,
    surface = DARK_SURFACE,
    themeText = DARK_THEME_TEXT
  ) => {
    document.body.innerHTML = `
      <div style="background-color: ${surface}; color: ${themeText}">
        <div id="letter">${html}</div>
      </div>
    `;
    const letter = document.getElementById('letter');
    makeTextReadable(letter);
    return letter;
  };

  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('fixes text whose own colour is unreadable on the surface', () => {
    const letter = render(
      '<span style="color: rgb(43, 47, 111)">Hello Tamsin</span>'
    );
    const span = letter.querySelector('span');

    expect(span.style.getPropertyValue('color')).toBe('rgb(145, 149, 212)');
    expect(span.style.getPropertyPriority('color')).toBe('important');
  });

  it('fixes text that inherits an unreadable colour', () => {
    const letter = render(
      '<div style="color: rgb(33, 33, 33)"><p>Thanks for the update</p></div>'
    );
    const paragraph = letter.querySelector('p');

    expect(paragraph.style.getPropertyValue('color')).toBe(
      'rgb(222, 222, 222)'
    );
    expect(paragraph.style.getPropertyPriority('color')).toBe('important');
  });

  it('keeps the colour of text on an email background when its parent is fixed', () => {
    const letter = render(`
      <div style="color: rgb(0, 0, 0)">
        Refund approved
        <span style="background-color: rgb(255, 255, 255)">within 5 days</span>
      </div>
    `);
    const highlighted = letter.querySelector('span');

    expect(letter.querySelector('div').style.getPropertyValue('color')).toBe(
      'rgb(255, 255, 255)'
    );
    expect(getComputedStyle(highlighted).color).toBe('rgb(0, 0, 0)');
  });

  it('fixes see-through text and keeps how see-through it is', () => {
    const letter = render(
      '<span style="color: rgba(0, 0, 0, 0.54)">Sent from my phone</span>'
    );
    const span = letter.querySelector('span');

    expect(span.style.getPropertyValue('color')).toBe(
      'rgba(255, 255, 255, 0.54)'
    );
  });

  it('leaves readable text as it was sent', () => {
    const letter = render(
      '<span style="color: rgb(237, 238, 240)">Readable</span>'
    );
    const span = letter.querySelector('span');

    expect(span.getAttribute('style')).toBe('color: rgb(237, 238, 240)');
  });

  it('leaves a colour the email set on a background the email set', () => {
    const letter = render(`
      <table>
        <tr>
          <td style="background-color: rgb(255, 255, 255)">
            <span style="color: rgb(33, 33, 33)">Order confirmed</span>
          </td>
        </tr>
      </table>
    `);
    const span = letter.querySelector('span');

    expect(span.getAttribute('style')).toBe('color: rgb(33, 33, 33)');
  });

  it('fixes theme coloured text that is unreadable on a background set by the email', () => {
    const letter = render(`
      <table>
        <tr>
          <td style="background-color: rgb(255, 255, 255)">
            <p>Your invoice is ready</p>
          </td>
        </tr>
      </table>
    `);
    const paragraph = letter.querySelector('p');

    expect(paragraph.style.getPropertyValue('color')).toBe('rgb(0, 0, 0)');
    expect(paragraph.style.getPropertyPriority('color')).toBe('important');
  });

  it('fixes theme coloured text that is unreadable on a dark background set by the email', () => {
    const letter = render(
      `
        <div style="background-color: rgb(20, 20, 20)">
          <p>Your parcel is on its way</p>
        </div>
      `,
      LIGHT_SURFACE,
      LIGHT_THEME_TEXT
    );

    expect(letter.querySelector('p').style.getPropertyValue('color')).toBe(
      'rgb(255, 255, 255)'
    );
  });

  it('judges text against the nearest background the email set', () => {
    const letter = render(`
      <div style="background-color: rgb(255, 255, 255)">
        <div style="background-color: rgb(20, 20, 20)">
          <p>Limited offer</p>
        </div>
      </div>
    `);

    expect(letter.querySelector('p').hasAttribute('style')).toBe(false);
  });

  it('leaves theme coloured text that is readable on a background set by the email', () => {
    const letter = render(`
      <div style="background-color: rgb(20, 20, 20)">
        <p>Your trial ends on Friday</p>
      </div>
    `);

    expect(letter.querySelector('p').hasAttribute('style')).toBe(false);
  });

  it('leaves text that sits on a see-through background set by the email', () => {
    const letter = render(`
      <div style="background-color: rgba(255, 255, 255, 0.1)">
        <p>Thanks for your patience</p>
      </div>
    `);

    expect(letter.querySelector('p').hasAttribute('style')).toBe(false);
  });

  it('leaves text that sits on a background image or gradient set by the email', () => {
    const images = [
      'url(https://example.com/hero.png)',
      'linear-gradient(rgb(255, 255, 255), rgb(238, 238, 238))',
    ];

    images.forEach(image => {
      const letter = render(`
        <div style="background-image: ${image}">
          <span style="color: rgb(33, 33, 33)">Summer sale</span>
        </div>
      `);
      const span = letter.querySelector('span');

      expect(span.getAttribute('style')).toBe('color: rgb(33, 33, 33)');
    });
  });

  it('does nothing when there is no surface behind the email', () => {
    const letter = document.createElement('div');
    letter.innerHTML = '<span style="color: rgb(33, 33, 33)">Detached</span>';

    makeTextReadable(letter);

    expect(letter.querySelector('span').getAttribute('style')).toBe(
      'color: rgb(33, 33, 33)'
    );
  });
});
