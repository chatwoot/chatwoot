import { mount } from '@vue/test-utils';
import Breadcrumb from '../Breadcrumb.vue';

describe('Breadcrumb', () => {
  it('mirrors the separator in RTL', () => {
    const wrapper = mount(Breadcrumb, {
      props: { items: [{ label: 'Contacts' }, { label: 'Sanaz' }] },
    });

    const separators = wrapper.findAll('.i-lucide-chevron-right');
    expect(separators).toHaveLength(1);
    expect(separators[0].classes()).toContain('rtl:rotate-180');
  });
});
