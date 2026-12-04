import { mount } from '@vue/test-utils';
import DropdownMenu from '../DropdownMenu.vue';
import DropdownItem from '../DropdownItem.vue';

const MenuWithSearch = {
  components: { DropdownMenu, DropdownItem },
  data() {
    return { labels: ['First', 'Second'] };
  },
  template: `
    <div>
      <input
        ref="searchbar"
        class="search"
        type="text"
        @keydown.down.prevent="$refs.menu.focusFirstItem()"
      />
      <DropdownMenu ref="menu" @exit-at-top="$refs.searchbar.focus()">
        <DropdownItem v-for="label in labels" :key="label">
          <button :aria-label="label" />
        </DropdownItem>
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

  it('follows the DOM order when an item mounts above existing items', async () => {
    wrapper.vm.labels = ['Zeroth', 'First', 'Second'];
    await wrapper.vm.$nextTick();

    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('Zeroth');

    pressKey('ArrowDown');
    expect(focusedLabel()).toBe('First');
  });

  it('ignores arrow keys from an input outside the menu', () => {
    const otherInput = wrapper.find('input.other').element;
    otherInput.focus();

    expect(pressKey('ArrowDown').defaultPrevented).toBe(false);
    expect(pressKey('ArrowUp').defaultPrevented).toBe(false);
    expect(document.activeElement).toBe(otherInput);
  });
});
