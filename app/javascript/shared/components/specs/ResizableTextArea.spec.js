import { mount } from '@vue/test-utils';
import ResizableTextArea from '../ResizableTextArea.vue';

describe('ResizableTextArea', () => {
  it('follows the direction of the typed text and inherits it when empty', async () => {
    const wrapper = mount(ResizableTextArea);
    expect(wrapper.attributes('dir')).toBeUndefined();

    await wrapper.setProps({ modelValue: 'Is it in stock?' });
    expect(wrapper.attributes('dir')).toBe('ltr');

    await wrapper.setProps({ modelValue: 'iPhone 15 دارید؟' });
    expect(wrapper.attributes('dir')).toBe('rtl');
  });
});
