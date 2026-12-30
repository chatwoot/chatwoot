import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import PhoneNumberInput from '../PhoneNumberInput.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: ref('fa') }),
}));

describe('PhoneNumberInput', () => {
  const mountInput = () =>
    mount(PhoneNumberInput, {
      props: { modelValue: '+982188776655' },
      global: { directives: { onClickaway: {} } },
    });
  const countries = wrapper =>
    wrapper.findAll('.max-h-52 button').map(button => button.text());

  it.each(['ایران', 'iran', '+98', 'ir'])(
    'finds a country by its name, dial code or country code: %s',
    async query => {
      const wrapper = mountInput();
      await wrapper.find('button').trigger('click');
      await wrapper.find('input[type="search"]').setValue(query);

      expect(countries(wrapper)).toContainEqual(
        expect.stringContaining('ایران')
      );
      expect(countries(wrapper).length).toBeLessThan(20);
    }
  );

  it('shows all countries again when the menu is reopened', async () => {
    const wrapper = mountInput();
    await wrapper.find('button').trigger('click');
    await wrapper.find('input[type="search"]').setValue('iran');
    expect(countries(wrapper)).toHaveLength(1);

    await wrapper.find('button').trigger('click');
    await wrapper.find('button').trigger('click');
    expect(countries(wrapper).length).toBeGreaterThan(200);
  });
});
