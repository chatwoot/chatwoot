import { mount } from '@vue/test-utils';
import DropdownItem from 'next/dropdown-menu/base/DropdownItem.vue';
import SingleSelect from '../SingleSelect.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

describe('SingleSelect', () => {
  const search = async (options, query) => {
    const wrapper = mount(SingleSelect, {
      props: { options, modelValue: {} },
      global: { directives: { onClickaway: {} } },
    });
    await wrapper.find('button').trigger('click');
    await wrapper.find('input').setValue(query);
    return wrapper.findAllComponents(DropdownItem).map(item => item.text());
  };

  it('finds a translated country by either name, without repeating it', async () => {
    const countries = [
      { id: 'IR', name: 'ایران', englishName: 'Iran' },
      { id: 'CU', name: 'Kuba', englishName: 'Cuba' },
    ];

    expect(await search(countries, 'ایران')).toEqual(['ایران']);
    expect(await search(countries, 'iran')).toEqual(['ایران']);
    expect(await search(countries, 'uba')).toEqual(['Kuba']);
  });

  it('searches other options by name', async () => {
    const agents = [
      { id: 1, name: 'Sanaz' },
      { id: 2, name: 'Goudarz' },
    ];

    expect(await search(agents, 'sanaz')).toEqual(['Sanaz']);
    expect(await search(agents, '')).toEqual(['Sanaz', 'Goudarz']);
  });
});
