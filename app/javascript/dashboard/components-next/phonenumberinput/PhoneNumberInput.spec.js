import { defineComponent, h, nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { useVuelidate } from '@vuelidate/core';
import PhoneNumberInput from './PhoneNumberInput.vue';

// A browser timezone with no country (e.g. UTC) yields no default dial code.
vi.mock('shared/components/PhoneInput/helper', () => ({
  getActiveCountryCode: () => '',
  getActiveDialCode: () => '',
}));

// Forms such as ContactsForm collect this component's validation through
// their own useVuelidate instance and disable submit while it is invalid.
const mountInForm = () => {
  const Form = defineComponent({
    setup(_, { expose }) {
      const v$ = useVuelidate();
      const phone = ref('');
      expose({ v$ });
      return () =>
        h(PhoneNumberInput, {
          modelValue: phone.value,
          'onUpdate:modelValue': value => {
            phone.value = value;
          },
        });
    },
  });
  return mount(Form, {
    global: { directives: { onClickaway: {} } },
  });
};

const isFormInvalid = wrapper => wrapper.vm.v$.$invalid;

describe('PhoneNumberInput', () => {
  it('keeps the form valid when the optional phone number is empty', async () => {
    const wrapper = mountInForm();
    await nextTick();

    expect(isFormInvalid(wrapper)).toBe(false);
  });

  it('requires a dial code once a phone number is typed', async () => {
    const wrapper = mountInForm();

    await wrapper.find('input[type="tel"]').setValue('9876543210');

    expect(isFormInvalid(wrapper)).toBe(true);
  });
});
