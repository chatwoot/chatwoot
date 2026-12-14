import { mount } from '@vue/test-utils';
import Input from '../Input.vue';

describe('Input', () => {
  it('forwards aria-label, maxlength, and min only to the input element while keeping class on the wrapper', () => {
    const wrapper = mount(Input, {
      props: {
        type: 'number',
        min: '1',
      },
      attrs: {
        class: 'w-24',
        'aria-label': 'Refund window',
        maxlength: '3',
      },
    });

    expect(wrapper.classes()).toContain('w-24');
    expect(wrapper.attributes('aria-label')).toBeUndefined();
    expect(wrapper.attributes('maxlength')).toBeUndefined();

    const input = wrapper.get('input');
    expect(input.attributes('aria-label')).toBe('Refund window');
    expect(input.attributes('maxlength')).toBe('3');
    expect(input.attributes('min')).toBe('1');
  });
});
