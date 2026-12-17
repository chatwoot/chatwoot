import { shallowMount } from '@vue/test-utils';
import Button from 'dashboard/components-next/button/Button.vue';
import Index from '../Index.vue';
import ReportExport from '../conversationExports/ReportExport.vue';
import ReportFilters from '../components/ReportFilters.vue';
import { useConversationExportAccess } from '../conversationExports/useConversationExportAccess';

vi.mock('../conversationExports/useConversationExportAccess', () => ({
  useConversationExportAccess: vi.fn(),
}));
vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
  useTrack: vi.fn(),
}));
const filters = {
  from: 1795305600,
  to: 1795391999,
  groupBy: { period: 'day' },
  businessHours: true,
};
function mountReport(allowed, query) {
  useConversationExportAccess.mockReturnValue(allowed);
  return shallowMount(Index, {
    global: {
      stubs: { ReportHeader: { template: '<header><slot/></header>' } },
      mocks: {
        $route: { params: { accountId: 1 }, query },
        $router: { replace: vi.fn() },
        $store: { dispatch: vi.fn() },
        $t: key => key,
      },
    },
  });
}
it('opens the Settings shortcut with the applied report dates and closes back to charts', async () => {
  const wrapper = mountReport(true, { action: 'export' });
  wrapper.getComponent(ReportFilters).vm.$emit('filterChange', filters);
  await wrapper.vm.$nextTick();
  const drawer = wrapper.getComponent(ReportExport);
  expect(drawer.props('initialFilters')).toEqual({
    created_at: {
      gte: new Date(filters.from * 1000).toISOString(),
      lt: new Date((filters.to + 1) * 1000).toISOString(),
    },
  });
  drawer.vm.$emit('close');
  await wrapper.vm.$nextTick();
  expect(wrapper.findComponent(ReportExport).exists()).toBe(false);
  expect(wrapper.findComponent({ name: 'ReportContainer' }).exists()).toBe(
    true
  );
  wrapper.unmount();
});

it('uses the latest report dates when Download is clicked', async () => {
  const wrapper = mountReport(true, {});
  const reportFilters = wrapper.getComponent(ReportFilters);
  reportFilters.vm.$emit('filterChange', filters);
  const from = 1796083200;
  const to = 1796169599;
  reportFilters.vm.$emit('filterChange', { ...filters, from, to });
  await wrapper.vm.$nextTick();
  expect(wrapper.findComponent(ReportExport).exists()).toBe(false);
  wrapper.getComponent(Button).vm.$emit('click');
  await wrapper.vm.$nextTick();
  expect(wrapper.getComponent(ReportExport).props('initialFilters')).toEqual({
    created_at: {
      gte: new Date(from * 1000).toISOString(),
      lt: new Date((to + 1) * 1000).toISOString(),
    },
  });
  wrapper.unmount();
});

it('keeps charts accessible without opening export for report-only users', async () => {
  const wrapper = mountReport(false, { action: 'export' });
  wrapper.getComponent(ReportFilters).vm.$emit('filterChange', filters);
  await wrapper.vm.$nextTick();
  expect(wrapper.findComponent(ReportExport).exists()).toBe(false);
  expect(wrapper.findComponent({ name: 'ReportContainer' }).exists()).toBe(
    true
  );
  wrapper.unmount();
});
