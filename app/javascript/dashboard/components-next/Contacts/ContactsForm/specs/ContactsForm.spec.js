import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import ContactsForm from '../ContactsForm.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: ref('fa') }),
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    currentAccount: ref({}),
    isCloudFeatureEnabled: () => false,
  }),
}));

describe('ContactsForm', () => {
  it('lists translated countries but saves the English name', async () => {
    const wrapper = shallowMount(ContactsForm);
    const select = wrapper.findComponent(ComboBox);

    expect(select.props('options')).toContainEqual({
      label: 'آلمان',
      value: 'DE',
      keywords: 'Germany',
    });

    await select.vm.$emit('update:modelValue', 'DE');

    expect(wrapper.emitted('update').at(-1)[0].additionalAttributes).toEqual(
      expect.objectContaining({ countryCode: 'DE', country: 'Germany' })
    );
  });
});
