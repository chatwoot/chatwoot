import { mount } from '@vue/test-utils';
import BackButton from '../BackButton.vue';

vi.mock('vue-router', () => ({ useRouter: () => ({ go: vi.fn() }) }));

describe('BackButton', () => {
  it('mirrors the arrow and its margin in RTL', () => {
    const wrapper = mount(BackButton, { props: { buttonLabel: 'Back' } });

    expect(wrapper.text()).toBe('Back');
    expect(wrapper.find('i').classes()).toEqual(
      expect.arrayContaining(['rtl:rotate-180', '-ms-1'])
    );
  });
});
