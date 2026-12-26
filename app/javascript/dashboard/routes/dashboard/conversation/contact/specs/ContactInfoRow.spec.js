import { shallowMount } from '@vue/test-utils';
import ContactInfoRow from '../ContactInfoRow.vue';

const mountComponent = (props, slots = {}) =>
  shallowMount(ContactInfoRow, {
    props: { icon: 'i-lucide-map-pin', ...props },
    slots,
    global: { mocks: { $t: key => key } },
  });

// Chrome Translate replaces each text node with a <font> element.
const translatePage = root => {
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  const textNodes = [];
  while (walker.nextNode()) {
    if (walker.currentNode.data.trim()) textNodes.push(walker.currentNode);
  }

  textNodes.forEach(textNode => {
    const font = document.createElement('font');
    font.textContent = textNode.data;
    textNode.replaceWith(font);
  });
};

describe('ContactInfoRow', () => {
  const markup = '<form><input name="field"></form><img src="x">Acme';

  it('renders values without a link as plain text', () => {
    const wrapper = mountComponent({ value: markup });

    expect(wrapper.find('form').exists()).toBe(false);
    expect(wrapper.find('input').exists()).toBe(false);
    expect(wrapper.find('img').exists()).toBe(false);
    expect(wrapper.text()).toContain(markup);
  });

  it('renders slot content next to the value', () => {
    const wrapper = mountComponent(
      { value: 'Northtown, Northland' },
      { default: '<span class="flag" />' }
    );

    expect(wrapper.find('.flag').exists()).toBe(true);
  });

  it('gives the value its own direction', () => {
    const wrapper = mountComponent({ value: '+982188776655' });

    expect(wrapper.find('.truncate').attributes('dir')).toBe('auto');
  });

  it('shows the new linked value after the browser translates the page', async () => {
    const wrapper = mountComponent({
      href: 'mailto:john@example.com',
      value: 'john@example.com',
    });
    translatePage(wrapper.element);

    await wrapper.setProps({
      href: 'mailto:julien@example.com',
      value: 'julien@example.com',
    });

    expect(wrapper.find('a').attributes('href')).toBe(
      'mailto:julien@example.com'
    );
    expect(wrapper.text()).toBe('julien@example.com');
  });

  it('shows the new unlinked value after the browser translates the page', async () => {
    const wrapper = mountComponent({ value: 'Acme' });
    translatePage(wrapper.element);

    await wrapper.setProps({ value: 'Globex' });

    expect(wrapper.text()).toBe('Globex');
  });
});
