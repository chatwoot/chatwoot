const keyboardEventsMock = vi.hoisted(() => ({
  mountedCallbacks: [],
  unmountedCallbacks: [],
  registeredKeybindings: {},
}));

vi.mock('vue', async importOriginal => ({
  ...(await importOriginal()),
  onMounted: vi.fn(callback =>
    keyboardEventsMock.mountedCallbacks.push(callback)
  ),
  onUnmounted: vi.fn(callback =>
    keyboardEventsMock.unmountedCallbacks.push(callback)
  ),
}));

vi.mock('dashboard/composables/useDetectKeyboardLayout', () => ({
  useDetectKeyboardLayout: vi.fn(() => Promise.resolve('QWERTY')),
}));

vi.mock('tinykeys', () => ({
  createKeybindingsHandler: vi.fn(keybindings => {
    keyboardEventsMock.registeredKeybindings = keybindings;
    return event => keybindings[event.shortcut]?.(event);
  }),
}));

import { useDetectKeyboardLayout } from 'dashboard/composables/useDetectKeyboardLayout';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { LAYOUT_QWERTZ } from 'shared/helpers/KeyboardHelpers';

const mount = async events => {
  useKeyboardEvents(events);
  await keyboardEventsMock.mountedCallbacks[0]();
  return keyboardEventsMock.registeredKeybindings;
};

describe('useKeyboardEvents', () => {
  beforeEach(() => {
    keyboardEventsMock.mountedCallbacks = [];
    keyboardEventsMock.unmountedCallbacks = [];
    keyboardEventsMock.registeredKeybindings = {};
  });

  it('should be defined', () => {
    expect(useKeyboardEvents).toBeDefined();
  });

  it('should return a function', () => {
    expect(useKeyboardEvents).toBeInstanceOf(Function);
  });

  it('registers keybindings on mount and removes the listener on unmount', async () => {
    const addEventListener = vi.spyOn(document, 'addEventListener');

    const keybindings = await mount({ 'ALT+KeyL': () => {} });
    expect(Object.keys(keybindings)).toEqual(['ALT+KeyL']);

    const { signal } = addEventListener.mock.calls[0][2];
    expect(signal.aborted).toBe(false);

    keyboardEventsMock.unmountedCallbacks[0]();
    expect(signal.aborted).toBe(true);
  });

  it('prefixes Shift on QWERTZ layouts for the affected keys', async () => {
    useDetectKeyboardLayout.mockResolvedValueOnce(LAYOUT_QWERTZ);

    const keybindings = await mount({ 'Alt+KeyL': () => {} });

    expect(Object.keys(keybindings)).toEqual(['Shift+Alt+KeyL']);
  });

  it('ignores shortcuts on focused typeable elements by default', async () => {
    const action = vi.fn();
    const keybindings = await mount({
      'Alt+KeyL': { action, allowOnFocusedInput: false },
    });

    keybindings['Alt+KeyL']({ target: document.createElement('textarea') });

    expect(action).not.toHaveBeenCalled();
  });

  it('runs shortcuts on focused typeable elements when allowed', async () => {
    const action = vi.fn();
    const keybindings = await mount({
      'Alt+KeyL': { action, allowOnFocusedInput: true },
    });

    keybindings['Alt+KeyL']({ target: document.createElement('textarea') });

    expect(action).toHaveBeenCalledTimes(1);
  });

  describe('AltGr guard', () => {
    let platform;

    // The tinykeys mock dispatches on event.shortcut, so this is the binding
    // the keystroke would match if it reached tinykeys.
    const pressOnDocument = ({ key, shortcut, ...modifiers }) => {
      const event = new KeyboardEvent('keydown', {
        key,
        code: 'KeyA',
        ...modifiers,
      });
      Object.defineProperty(event, 'shortcut', { value: shortcut });
      document.dispatchEvent(event);
    };

    beforeEach(() => {
      platform = vi.spyOn(navigator, 'platform', 'get');
      platform.mockReturnValue('Win32');
    });

    afterEach(() => {
      keyboardEventsMock.unmountedCallbacks.forEach(callback => callback());
      platform.mockRestore();
    });

    it('does not run a $mod+Alt shortcut when AltGr types a character', async () => {
      const action = vi.fn();
      await mount({ '$mod+Alt+KeyA': { action, allowOnFocusedInput: true } });

      // AltGr+A on a Polish layout types "ą".
      pressOnDocument({
        key: 'ą',
        shortcut: '$mod+Alt+KeyA',
        modifierAltGraph: true,
      });

      expect(action).not.toHaveBeenCalled();
    });

    it('still runs the shortcut for Ctrl+Alt without AltGraph', async () => {
      const action = vi.fn();
      await mount({ '$mod+Alt+KeyA': { action, allowOnFocusedInput: true } });

      // Ctrl+Alt+A on a US layout.
      pressOnDocument({
        key: 'a',
        shortcut: '$mod+Alt+KeyA',
        ctrlKey: true,
        altKey: true,
      });

      expect(action).toHaveBeenCalledTimes(1);
    });
  });
});
