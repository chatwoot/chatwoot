import { flushPromises, shallowMount } from '@vue/test-utils';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ContactsForm from '../ContactsForm.vue';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount: { value: null } }),
}));

const makeContact = countryCode => ({
  id: 1,
  name: 'Test Contact',
  email: 'contact@example.test',
  countryCode,
  additionalAttributes: { city: 'Busan', country: 'South Korea' },
});

const changeCity = async wrapper => {
  const city = wrapper
    .findAllComponents(Input)
    .find(input => input.props('modelValue') === 'Busan');
  city.vm.$emit('update:modelValue', 'Incheon');
  await flushPromises();
  return wrapper.emitted('update').at(-1)[0];
};

describe('ContactsForm country updates', () => {
  it('omits the country fields when saving an untouched contact', () => {
    const contact = makeContact(null);
    const wrapper = shallowMount(ContactsForm, {
      props: { contactData: contact },
    });

    const update = wrapper.vm.getUpdateParams(contact);

    expect(update.countryCode).toBeUndefined();
    expect(update.additionalAttributes).toEqual({ city: 'Busan' });
  });

  it.each([null, 'GB'])(
    'does not send the existing country %s when only the city changes',
    async countryCode => {
      const wrapper = shallowMount(ContactsForm, {
        props: { contactData: makeContact(countryCode) },
      });

      const update = await changeCity(wrapper);

      expect(update.additionalAttributes.city).toBe('Incheon');
      expect(update.countryCode).toBeUndefined();
    }
  );

  it('sends an empty string when the selected country is cleared', async () => {
    const wrapper = shallowMount(ContactsForm, {
      props: { contactData: makeContact('GB') },
    });

    wrapper.getComponent(ComboBox).vm.$emit('update:modelValue', '');
    await flushPromises();

    expect(wrapper.emitted('update').at(-1)[0].countryCode).toBe('');
  });

  it('omits a changed country after the saved value is reflected in the form', async () => {
    const wrapper = shallowMount(ContactsForm, {
      props: { contactData: makeContact(null) },
    });

    wrapper.getComponent(ComboBox).vm.$emit('update:modelValue', 'GB');
    await flushPromises();
    expect(wrapper.emitted('update').at(-1)[0].countryCode).toBe('GB');
    await wrapper.setProps({ contactData: makeContact('GB') });

    expect((await changeCity(wrapper)).countryCode).toBeUndefined();
    expect(wrapper.getComponent(ComboBox).props('modelValue')).toBe('GB');
  });
});
