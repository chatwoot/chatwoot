import { mount } from '@vue/test-utils';
import SettingsAccordion from '../SettingsAccordion.vue';

const mountComponent = (props = {}) =>
  mount(SettingsAccordion, {
    props: { title: 'Identity Validation', ...props },
    slots: { default: '<div class="content" />' },
  });

const clickHeading = wrapper => wrapper.find('span').trigger('click');

describe('SettingsAccordion', () => {
  it('removes the content when the admin collapses it', async () => {
    const wrapper = mountComponent();
    expect(wrapper.find('.content').exists()).toBe(true);

    await clickHeading(wrapper);

    expect(wrapper.find('.content').exists()).toBe(false);
  });

  it('keeps the same content mounted across a collapse when asked to', async () => {
    const wrapper = mountComponent({ keepMounted: true });
    const content = wrapper.find('.content').element;

    await clickHeading(wrapper);

    expect(wrapper.find('.content').element).toBe(content);
    expect(content.parentElement.style.display).toBe('none');

    await clickHeading(wrapper);

    expect(wrapper.find('.content').element).toBe(content);
    expect(content.parentElement.style.display).toBe('');
  });
});
