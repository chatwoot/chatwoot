import { isApple } from './platform';

export const isEnter = e => {
  return e.key === 'Enter';
};

export const isEscape = e => {
  return e.key === 'Escape';
};

// IME users (Vietnamese, Chinese, Japanese, Korean) press Enter to finish a
// word, not to send. keyCode 229 is the older way browsers report this.
export const isComposing = e => {
  return e.isComposing || e.keyCode === 229;
};

export const hasPressedShift = e => {
  return e.shiftKey;
};

export const hasPressedCommand = e => {
  return e.metaKey;
};

// True when the platform's "command" modifier is held: Cmd (metaKey) on
// Apple platforms (macOS, iOS/iPadOS hardware keyboards), Ctrl (ctrlKey)
// elsewhere. Mirrors the `$mod` convention used by tinykeys and
// prosemirror-keymap so the editor and the app agree on what counts as the
// send modifier.
export const hasPressedMod = e => Boolean(isApple() ? e.metaKey : e.ctrlKey);

export const hasPressedEnterAndNotCmdOrShift = e => {
  return isEnter(e) && !hasPressedMod(e) && !hasPressedShift(e);
};

// Detects the platform-aware "send" shortcut: Cmd+Enter on Apple platforms,
// Ctrl+Enter on Windows/Linux.
export const hasPressedCommandAndEnter = e => hasPressedMod(e) && isEnter(e);

// If layout is QWERTZ then we add the Shift+keysToModify to fix an known issue
// https://github.com/chatwoot/chatwoot/issues/9492
export const keysToModifyInQWERTZ = new Set(['Alt+KeyP', 'Alt+KeyL']);

/**
 * True when AltGr was held for this keydown on Windows, which means the
 * keystroke is typing a character and must not be matched as a shortcut.
 *
 * On Win32 tinykeys treats an AltGraph modifier state as satisfying both
 * `Control` and `Alt`, so AltGr+<letter> matches `$mod+Alt+<letter>`: on a
 * Polish layout "ą" (AltGr+A) fired "add attachment" and "ę" (AltGr+E) fired
 * "resolve and next". Elsewhere tinykeys maps AltGraph to `Alt` only, and
 * Firefox on macOS reports AltGraph for every Option keydown, so the guard is
 * scoped to Win32 to leave Option shortcuts on macOS untouched.
 *
 * @param {KeyboardEvent} e - The keyboard event object.
 * @returns {boolean} `true` when AltGr was held on Windows.
 */
export const isAltGraphEvent = e =>
  navigator.platform === 'Win32' &&
  typeof e.getModifierState === 'function' &&
  e.getModifierState('AltGraph');

export const LAYOUT_QWERTY = 'QWERTY';
export const LAYOUT_QWERTZ = 'QWERTZ';
export const LAYOUT_AZERTY = 'AZERTY';

/**
 * Determines whether the active element is typeable.
 *
 * @param {KeyboardEvent} e - The keyboard event object.
 * @returns {boolean} `true` if the active element is typeable, `false` otherwise.
 *
 * @example
 * document.addEventListener('keydown', e => {
 *   if (isActiveElementTypeable(e)) {
 *     handleTypeableElement(e);
 *   }
 * });
 */
export const isActiveElementTypeable = e => {
  /** @type {HTMLElement | null} */
  // @ts-ignore
  const activeElement = e.target || document.activeElement;

  return !!(
    activeElement?.tagName === 'INPUT' ||
    activeElement?.tagName === 'NINJA-KEYS' ||
    activeElement?.tagName === 'TEXTAREA' ||
    activeElement?.contentEditable === 'true' ||
    activeElement?.className?.includes('ProseMirror')
  );
};
