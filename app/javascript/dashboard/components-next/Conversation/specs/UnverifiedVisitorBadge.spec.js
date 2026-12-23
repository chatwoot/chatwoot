import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import UnverifiedVisitorBadge from '../UnverifiedVisitorBadge.vue';

const globalConfig = ref({});

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => globalConfig,
}));

withFullI18n();

describe('UnverifiedVisitorBadge', () => {
  let wrapper;

  const openBadge = async () => {
    wrapper = mount(UnverifiedVisitorBadge, {
      global: { stubs: { teleport: true } },
      attachTo: document.body,
    });
    await wrapper.find('button').trigger('click');
    await flushPromises();
  };

  afterEach(() => {
    wrapper?.unmount();
    document.body.innerHTML = '';
  });

  it('names the branded installation in the explanation', async () => {
    globalConfig.value = { installationName: 'Acme Desk' };
    await openBadge();

    expect(wrapper.text()).toContain('Acme Desk cannot confirm who');
    expect(wrapper.text()).not.toContain('Chatwoot');
  });

  it('keeps Chatwoot when no installation name is set', async () => {
    globalConfig.value = {};
    await openBadge();

    expect(wrapper.text()).toContain('Chatwoot cannot confirm who');
  });
});
