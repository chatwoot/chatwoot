import { mount } from '@vue/test-utils';
import Menu from '../ExportTypeMenu.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
const global = {
  stubs: {
    Button: { template: '<button/>', props: ['label'] },
    DropdownMenu: {
      props: ['menuItems'],
      template:
        '<div><button v-for="item in menuItems" :key="item.action" @click="$emit(\'action\', item)">{{item.action}}</button></div>',
    },
  },
  mocks: { $t: key => key },
};
it('offers only permitted types and delegates the selected workflow', async () => {
  const wrapper = mount(Menu, { global });
  await wrapper.get('button').trigger('click');
  expect(wrapper.text()).toBe('contacts');
  await wrapper.setProps({ conversations: true });
  await wrapper.findAll('button').at(-1).trigger('click');
  expect(wrapper.emitted('select')).toEqual([['conversations']]);
  expect(wrapper.findAll('button')).toHaveLength(1);
  wrapper.unmount();
});
