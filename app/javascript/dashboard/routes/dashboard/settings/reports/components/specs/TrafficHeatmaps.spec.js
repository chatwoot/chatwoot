import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ReportsAPI from 'dashboard/api/reports';
import { useAlert } from 'dashboard/composables';
import ConversationHeatmapContainer from '../heatmaps/ConversationHeatmapContainer.vue';
import HeatmapDateRangeSelector from '../heatmaps/HeatmapDateRangeSelector.vue';
import ResolutionHeatmapContainer from '../heatmaps/ResolutionHeatmapContainer.vue';
import ReportDrilldownDrawer from '../ReportDrilldownDrawer.vue';

vi.mock('dashboard/api/reports', () => ({
  default: { getReports: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: { value: 'en' } }),
}));

describe('Traffic heatmap drill-downs', () => {
  const timestamp = new Date(2026, 11, 4, 10).getTime() / 1000;
  let wrapper;

  const mountHeatmap = (component, role = 'administrator') => {
    const store = createStore({
      getters: {
        'inboxes/getInboxes': () => [],
        getCurrentRole: () => role,
      },
      actions: { 'inboxes/get': vi.fn() },
    });
    wrapper = mount(component, {
      global: {
        plugins: [store],
        mocks: {
          $t: key => key,
        },
        directives: {
          'on-clickaway': () => {},
        },
        stubs: {
          ReportDrilldownDrawer: true,
        },
      },
    });
    return wrapper;
  };

  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date(2026, 11, 4, 12));
    ReportsAPI.getReports.mockResolvedValue({
      data: [{ timestamp, value: 2 }],
    });
  });

  afterEach(() => {
    wrapper?.unmount();
    vi.resetAllMocks();
    vi.useRealTimers();
  });

  it.each([
    {
      metric: 'conversations_count',
      component: ConversationHeatmapContainer,
      value: 2,
    },
    {
      metric: 'resolutions_count',
      component: ResolutionHeatmapContainer,
      value: 2,
    },
    {
      metric: 'conversations_count',
      component: ConversationHeatmapContainer,
      value: 0,
    },
  ])(
    'opens the $metric drawer for a cell with $value records',
    async ({ metric, component, value }) => {
      ReportsAPI.getReports.mockResolvedValueOnce({
        data: [{ timestamp, value }],
      });
      mountHeatmap(component);
      await flushPromises();

      const { from, to } = ReportsAPI.getReports.mock.lastCall[0];
      await wrapper.get('button[role="gridcell"]').trigger('click');

      expect(wrapper.getComponent(ReportDrilldownDrawer).props()).toMatchObject(
        {
          open: true,
          metric,
          bucketTimestamp: timestamp,
          bucketValue: value,
          bucketLabel: 'Dec 4, 2026 10:00',
          from,
          to,
          type: 'account',
          groupBy: 'hour',
          businessHours: false,
        }
      );
    }
  );

  it('uses the new date range when an older request finishes after the filter changes', async () => {
    let resolveOldRange;
    ReportsAPI.getReports.mockReturnValueOnce(
      new Promise(resolve => {
        resolveOldRange = resolve;
      })
    );
    mountHeatmap(ResolutionHeatmapContainer);
    await flushPromises();

    const rangeStart = new Date(2026, 10, 21);
    const selector = wrapper.getComponent(HeatmapDateRangeSelector);
    selector.vm.$emit('update:from', rangeStart);
    selector.vm.$emit('update:daysNum', 13);
    await flushPromises();

    resolveOldRange({ data: [{ timestamp, value: 9 }] });
    await flushPromises();

    expect(ReportsAPI.getReports.mock.calls[0][0].signal.aborted).toBe(true);
    await wrapper.get('button[role="gridcell"]').trigger('click');
    expect(wrapper.getComponent(ReportDrilldownDrawer).props()).toMatchObject({
      open: true,
      from: rangeStart.getTime() / 1000,
      bucketValue: 2,
    });
  });

  it('keeps record access restricted to administrators', async () => {
    mountHeatmap(ConversationHeatmapContainer, 'agent');
    await flushPromises();

    await wrapper.get('button[role="gridcell"]').trigger('click');

    expect(useAlert).toHaveBeenCalledWith('REPORT.DRILLDOWN.ADMIN_ONLY');
    expect(wrapper.getComponent(ReportDrilldownDrawer).props('open')).toBe(
      false
    );
  });
});
