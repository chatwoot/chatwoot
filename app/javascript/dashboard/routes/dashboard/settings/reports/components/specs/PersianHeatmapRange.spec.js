import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ReportsAPI from 'dashboard/api/reports';
import ConversationHeatmapContainer from '../heatmaps/ConversationHeatmapContainer.vue';
import HeatmapDateRangeSelector from '../heatmaps/HeatmapDateRangeSelector.vue';

const i18nState = vi.hoisted(() => ({ locale: { value: 'fa' } }));

vi.mock('dashboard/api/reports', () => ({
  default: { getReports: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: i18nState.locale }),
}));

describe('Persian heatmap range', () => {
  afterEach(() => {
    vi.resetAllMocks();
    vi.useRealTimers();
  });

  it('requests the current Jalali month for the "This month" heatmap filter', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date(2026, 3, 5, 12)); // 16 Farvardin 1405
    ReportsAPI.getReports.mockResolvedValue({ data: [] });

    const store = createStore({
      getters: {
        'inboxes/getInboxes': () => [],
        getCurrentRole: () => 'administrator',
      },
      actions: { 'inboxes/get': vi.fn() },
    });
    const wrapper = mount(ConversationHeatmapContainer, {
      global: {
        plugins: [store],
        mocks: { $t: key => key },
        directives: { 'on-clickaway': () => {} },
        stubs: { ReportDrilldownDrawer: true },
      },
    });
    await flushPromises();

    const selector = wrapper.getComponent(HeatmapDateRangeSelector);
    selector.vm.$emit('rangeTypeChange', 'month');
    selector.vm.$emit('monthOffsetChange', 0);
    selector.vm.$emit('update:from', new Date(2026, 2, 21));
    selector.vm.$emit('update:to', new Date(2026, 3, 5));
    selector.vm.$emit('update:daysNum', null);
    await flushPromises();

    const { from, to } = ReportsAPI.getReports.mock.lastCall[0];
    // 1 Farvardin 1405 (21 March 2026) through end of today, not 1 April.
    expect(from).toBe(
      Math.floor(new Date(2026, 2, 21, 0, 0, 0, 0).getTime() / 1000)
    );
    expect(to).toBe(
      Math.floor(new Date(2026, 3, 5, 23, 59, 59, 999).getTime() / 1000)
    );
    wrapper.unmount();
  });
});
