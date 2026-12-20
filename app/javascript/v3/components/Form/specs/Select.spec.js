import { mount } from '@vue/test-utils';
import FormSelect from '../Select.vue';

describe('FormSelect', () => {
  const props = { name: 'language', label: 'Language' };
  const global = { stubs: { FluentIcon: true } };

  it('selects the current value and shows the placeholder when cleared', async () => {
    const wrapper = mount(FormSelect, {
      global,
      props: {
        ...props,
        modelValue: 'fr',
        placeholder: 'Choose a language',
        options: [
          { value: 'en', label: 'English' },
          { value: 'fr', label: 'French' },
        ],
      },
    });
    const select = wrapper.get('select').element;

    expect(select.value).toBe('fr');
    await wrapper.setProps({ modelValue: '' });
    expect(select.selectedOptions[0].text).toBe('Choose a language');
  });

  it('prefers the empty account language option over the placeholder', async () => {
    const wrapper = mount(FormSelect, {
      global,
      props: { ...props, modelValue: '' },
      slots: {
        default: `
          <option value="">Use account default</option>
          <option value="fr">French</option>
        `,
      },
    });
    const select = wrapper.get('select');

    expect(select.element.selectedOptions[0].text).toBe('Use account default');
    await select.setValue('fr');
    expect(wrapper.emitted('update:modelValue')).toEqual([['fr']]);
  });
});
