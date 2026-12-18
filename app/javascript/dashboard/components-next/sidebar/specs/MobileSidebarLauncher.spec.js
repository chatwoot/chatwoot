import { mount } from '@vue/test-utils';
import { reactive } from 'vue';
import settingsLocale from 'dashboard/i18n/locale/en/settings.json';
import MobileSidebarLauncher from '../MobileSidebarLauncher.vue';

const mockRoute = reactive({ name: 'home' });

vi.mock('vue-router', () => ({
  useRoute: () => mockRoute,
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: key => {
      const [section, field] = key.split('.');
      return settingsLocale[section]?.[field] || key;
    },
  }),
}));

describe('MobileSidebarLauncher', () => {
  beforeEach(() => {
    mockRoute.name = 'home';
  });

  it('gives the launcher button an accessible name and collapsed state by default', () => {
    const wrapper = mount(MobileSidebarLauncher, {
      props: { isMobileSidebarOpen: false },
    });

    const button = wrapper.find('button');
    expect(button.exists()).toBe(true);
    expect(button.attributes('type')).toBe('button');
    expect(button.attributes('aria-label')).toBe('Open menu');
    expect(button.attributes('aria-expanded')).toBe('false');
    expect(button.attributes('aria-controls')).toBe('dashboard-sidebar');
  });

  it('updates accessible name and expanded state when the mobile sidebar is open', () => {
    const wrapper = mount(MobileSidebarLauncher, {
      props: { isMobileSidebarOpen: true },
    });

    const button = wrapper.find('button');
    expect(button.attributes('aria-label')).toBe('Close menu');
    expect(button.attributes('aria-expanded')).toBe('true');
  });

  it('emits toggle when clicked', async () => {
    const wrapper = mount(MobileSidebarLauncher);

    await wrapper.find('button').trigger('click');

    expect(wrapper.emitted('toggle')).toHaveLength(1);
  });

  it('does not render on conversation routes', () => {
    mockRoute.name = 'inbox_conversation';
    const wrapper = mount(MobileSidebarLauncher);

    expect(wrapper.find('button').exists()).toBe(false);
  });
});
