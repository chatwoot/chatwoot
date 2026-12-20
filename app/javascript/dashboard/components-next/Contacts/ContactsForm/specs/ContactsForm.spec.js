import { shallowMount } from '@vue/test-utils';
import ContactsForm from '../ContactsForm.vue';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount: { value: null } }),
}));

describe('ContactsForm changes', () => {
  const contactData = { id: 1, name: 'Jo Doe', companyId: null };
  const mountForm = () =>
    shallowMount(ContactsForm, { props: { contactData, isDetailsView: true } });

  it('keeps unsaved fields when a company is normalized, chosen or removed', async () => {
    const wrapper = mountForm();
    const { state, getChangedFields } = wrapper.vm;
    state.additionalAttributes.country = 'France';

    const changeCompany = async companyId => {
      state.companyId = companyId;
      await wrapper.setProps({ contactData: { ...contactData, ...state } });

      expect(getChangedFields()).toEqual({
        ...(companyId && { companyId }),
        additionalAttributes: { country: 'France' },
      });
    };

    await changeCompany('');
    await changeCompany(5);
    await changeCompany('');

    await wrapper.setProps({ contactData: { id: 2, name: 'Sam' } });
    expect(getChangedFields()).toEqual({});
    expect(state.name).toBe('Sam');
  });

  it('marks only submitted values as saved', () => {
    const { state, getChangedFields, markFieldsSaved } = mountForm().vm;
    state.additionalAttributes.socialProfiles.github = 'first';
    const submitted = getChangedFields();
    state.additionalAttributes.socialProfiles.github = 'second';
    markFieldsSaved(submitted);

    expect(getChangedFields().additionalAttributes.socialProfiles.github).toBe(
      'second'
    );
    state.additionalAttributes.socialProfiles.github = 'first';
    expect(getChangedFields()).toEqual({});
  });
});
