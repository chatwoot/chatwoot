import { mount, shallowMount } from '@vue/test-utils';
import Breadcrumb from 'dashboard/components-next/breadcrumb/Breadcrumb.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import BackButton from '../widgets/BackButton.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: vi.fn(), go: vi.fn() }),
}));

describe('dashboard directional icons in RTL', () => {
  it('mirrors the breadcrumb separator', () => {
    const wrapper = shallowMount(Breadcrumb, {
      props: { items: [{ label: 'Contacts' }, { label: 'Sara' }] },
    });

    expect(wrapper.findComponent(Icon).classes()).toContain('rtl:rotate-180');
  });

  it('mirrors the back button chevron', () => {
    const wrapper = mount(BackButton, { props: { buttonLabel: 'Back' } });

    expect(wrapper.find('.i-lucide-chevron-left').classes()).toContain(
      'rtl:rotate-180'
    );
  });
});
