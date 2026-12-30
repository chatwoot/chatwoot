import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationBox from '../ConversationBox.vue';
import WooCommerceOrdersTab from '../WooCommerceOrdersTab.vue';

const buildStore = () =>
  createStore({
    getters: {
      getSelectedChat: () => ({
        id: 30,
        inbox_id: 2,
        meta: { sender: { id: 22 } },
      }),
    },
    modules: {
      dashboardApps: {
        namespaced: true,
        getters: {
          getRecords: () => [],
        },
        actions: {
          get: vi.fn(),
        },
      },
      integrations: {
        namespaced: true,
        getters: {
          getIntegration: () => () => ({ enabled: true }),
        },
        actions: {
          get: vi.fn(),
        },
      },
      conversationLabels: {
        namespaced: true,
        actions: {
          get: vi.fn(),
        },
      },
      inboxAssignableAgents: {
        namespaced: true,
        actions: {
          fetch: vi.fn(),
        },
      },
    },
  });

const mountBox = () =>
  shallowMount(ConversationBox, {
    global: {
      plugins: [buildStore()],
      mocks: {
        $t: key => key,
      },
      stubs: {
        'woot-tabs': true,
        'woot-tabs-item': true,
      },
    },
  });

describe('ConversationBox', () => {
  it('keeps the WooCommerce orders tab filling the conversation pane', async () => {
    const wrapper = mountBox();

    wrapper.vm.onDashboardAppTabChange(1);
    await wrapper.vm.$nextTick();

    const ordersTab = wrapper.findComponent(WooCommerceOrdersTab);
    expect(ordersTab.exists()).toBe(true);
    expect(ordersTab.classes()).toContain('h-full');
  });
});
