import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import CompanyPeopleList from '../CompanyPeopleList.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: ref('fa') }),
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ query: {} }),
  useRouter: () => ({ replace: vi.fn() }),
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: ref(1) }),
}));

vi.mock('dashboard/stores/companies', () => ({
  useCompaniesStore: () => ({
    // The store keeps the keys of additional attributes in snake_case
    companyContacts: [
      {
        id: 1,
        name: 'Sanaz',
        additionalAttributes: {
          city: 'Berlin',
          country: 'Germany',
          country_code: 'DE',
        },
      },
    ],
    companyContactsMeta: {},
    getUIFlags: {},
    getCompanyContacts: vi.fn(),
  }),
}));

describe('CompanyPeopleList', () => {
  it('shows the flag and the translated country of a contact', () => {
    const wrapper = mount(CompanyPeopleList, {
      props: { company: { id: 1 } },
      global: {
        directives: { tooltip: {} },
        stubs: { Avatar: true, Button: true },
      },
    });

    expect(wrapper.text()).toContain('Berlin, آلمان');
    expect(wrapper.findComponent(Flag).props('country')).toBe('DE');
  });
});
