import { flushPromises, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import ReportFilters from '../components/ReportFilters.vue';

it('retains the export shortcut across report filter URL initialization', async () => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        name: 'conversation_reports',
        path: '/reports',
        component: { template: '<main/>' },
      },
    ],
  });
  await router.push({
    name: 'conversation_reports',
    query: { action: 'export' },
  });
  await router.isReady();
  const wrapper = shallowMount(ReportFilters, {
    props: { showEntityFilter: false },
    global: { plugins: [router, createStore({})], mocks: { $t: key => key } },
  });
  await flushPromises();
  const { from, to } = wrapper.emitted('filterChange')[0][0];
  expect(router.currentRoute.value.query).toMatchObject({
    action: 'export',
    from: String(from),
    to: String(to),
  });
  wrapper.unmount();
});
