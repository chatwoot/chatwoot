import { mount } from '@vue/test-utils';
import DropdownMenu from '../DropdownMenu.vue';
import DropdownItem from '../DropdownItem.vue';

const MenuWithSearch = {
  components: { DropdownMenu, DropdownItem },
  template: `
    <div>
      <input
        ref="searchbar"
        class="search"
        type="text"
        @keydown.down.prevent="$refs.menu.focusFirstItem()"
      />
      <DropdownMenu ref="menu" @exit-at-top="$refs.searchbar.focus()">
        <DropdownItem><button aria-label="First" /></DropdownItem>
        <DropdownItem><button aria-label="Second" /></DropdownItem>
      </DropdownMenu>
      <input class="other" type="text" />
    </div>
  `,
};

const pressKey = key => {
  const event = new KeyboardEvent('keydown', {
    key,
    bubbles: true,
    cancelable: true,
  });
  document.activeElement.dispatchEvent(event);
  return event;
};

const focusedLabel = () => document.activeElement.getAttribute('aria-label');

describe('DropdownMenu', () => {
  let wrapper;
  let searchInput;

  beforeEach(() => {
    wrapper = mount(MenuWithSearch, { attachTo: document.body });
    searchInput = wrapper.find('input.search').element;
    searchInput.focus();
  });

  afterEach(() => {
    wrapper.unmount();
  });

  it('moves focus from the search input through the menu buttons', () => {
    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('First');

    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('Second');

    pressKey('ArrowUp');
    expect(focusedLabel()).toBe('First');
  });

  it('stops at the last button', () => {
    pressKey('ArrowDown');
    pressKey('ArrowDown');
    pressKey('ArrowDown');

    expect(focusedLabel()).toBe('Second');
  });

  it('returns focus to the search input on ArrowUp from the first button', () => {
    pressKey('ArrowDown');
    pressKey('ArrowUp');

    expect(document.activeElement).toBe(searchInput);
  });

  it('cancels the default scroll when it moves focus', () => {
    pressKey('ArrowDown');

    expect(pressKey('ArrowDown').defaultPrevented).toBe(true);
  });

  it('ignores arrow keys from an input outside the menu', () => {
    const otherInput = wrapper.find('input.other').element;
    otherInput.focus();

    expect(pressKey('ArrowDown').defaultPrevented).toBe(false);
    expect(pressKey('ArrowUp').defaultPrevented).toBe(false);
    expect(document.activeElement).toBe(otherInput);
  });
});
