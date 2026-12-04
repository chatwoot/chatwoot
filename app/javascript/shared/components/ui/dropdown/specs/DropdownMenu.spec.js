import { mount, flushPromises } from '@vue/test-utils';
import DropdownMenu from '../DropdownMenu.vue';
import DropdownItem from '../DropdownItem.vue';
import { LAYOUT_QWERTY } from 'shared/helpers/KeyboardHelpers';

vi.mock('dashboard/composables/useDetectKeyboardLayout', () => ({
  useDetectKeyboardLayout: () => Promise.resolve(LAYOUT_QWERTY),
}));

const MenuWithSearch = {
  components: { DropdownMenu, DropdownItem },
  template: `
    <div>
      <input class="search" type="text" />
      <DropdownMenu>
        <DropdownItem><button aria-label="First" /></DropdownItem>
        <DropdownItem><button aria-label="Second" /></DropdownItem>
      </DropdownMenu>
    </div>
  `,
};

const pressKey = key => {
  document.activeElement.dispatchEvent(
    new KeyboardEvent('keydown', { key, bubbles: true })
  );
};

const focusedLabel = () => document.activeElement.getAttribute('aria-label');

describe('DropdownMenu', () => {
  let wrapper;

  beforeEach(async () => {
    wrapper = mount(MenuWithSearch, { attachTo: document.body });
    await flushPromises();
  });

  afterEach(() => {
    wrapper.unmount();
  });

  it('moves focus from a focused search input through the menu buttons', async () => {
    const input = wrapper.find('input.search');
    await input.setValue('se');
    input.element.focus();

    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('First');

    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('Second');

    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('First');

    pressKey('ArrowUp');
    expect(focusedLabel()).toBe('Second');
  });
});
