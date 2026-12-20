import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import UpgradePage from '../UpgradePage.vue';

vi.mock('vue-router', () => ({
  useRouter: () => ({}),
  useRoute: () => ({ params: { accountId: '1' } }),
}));

describe('UpgradePage', () => {
  afterEach(() => vi.unstubAllGlobals());

  it.each([
    ['Cloud Enterprise', true, true, 1],
    ['self-hosted Enterprise', true, false, 0],
    ['Community', false, false, 0],
  ])(
    'requests plan limits only on Cloud (%s)',
    (_, enterprise, cloud, calls) => {
      vi.stubGlobal('chatwootConfig', { isEnterprise: String(enterprise) });
      const fetchLimits = vi.fn();
      const store = createStore({
        getters: {
          'globalConfig/isOnChatwootCloud': () => cloud,
          'accounts/getAccount': () => () => null,
        },
        actions: { 'accounts/limits': fetchLimits },
      });

      const wrapper = mount(UpgradePage, { global: { plugins: [store] } });

      expect(fetchLimits).toHaveBeenCalledTimes(calls);
      wrapper.unmount();
    }
  );
});
