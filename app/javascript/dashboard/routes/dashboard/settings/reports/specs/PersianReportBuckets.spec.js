import { shallowMount } from '@vue/test-utils';
import ReportContainer from '../ReportContainer.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/composables/useReportMetrics', () => ({
  useReportMetrics: () => ({
    calculateTrend: () => 0,
    isAverageMetricType: () => false,
  }),
}));

describe('Persian report bucket labels', () => {
  // 15 April 2026 = 26 Farvardin 1405, inside Gregorian April 2026.
  const date = new Date(2026, 3, 15, 12);
  const timestamp = Math.floor(date.getTime() / 1000);

  const mountReport = period =>
    shallowMount(ReportContainer, {
      props: {
        from: timestamp - 3600,
        to: timestamp + 3600,
        groupBy: { period },
        reportType: 'account',
        reportKeys: { CONVERSATIONS: 'conversations_count' },
      },
      global: {
        mocks: {
          $t: key => key,
          $store: {
            getters: {
              getAccountReports: {
                isFetching: { conversations_count: false },
                data: {
                  conversations_count: [{ timestamp, value: 3 }],
                },
              },
              getCurrentRole: 'administrator',
            },
          },
        },
        stubs: {
          ChartStats: true,
          ReportDrilldownDrawer: true,
          BarChart: true,
        },
      },
    });

  const categoriesFor = period => {
    const wrapper = mountReport(period);
    const { categories } = wrapper.vm.getChartData({
      KEY: 'conversations_count',
      NAME: 'Conversations',
    });
    wrapper.unmount();
    return categories;
  };

  beforeEach(() => {
    document.documentElement.lang = 'fa';
  });

  afterEach(() => {
    document.documentElement.lang = 'en';
  });

  it('keeps Gregorian month buckets labelled as Gregorian periods', () => {
    const expected = new Intl.DateTimeFormat('fa-IR', {
      month: 'short',
      year: 'numeric',
      calendar: 'gregory',
    }).format(date);
    const [label] = categoriesFor('month');

    expect(label).toBe(expected);
    expect(label).not.toContain('فروردین');
  });

  it('keeps Gregorian year buckets labelled with the Gregorian year', () => {
    expect(categoriesFor('year')).toEqual(['۲۰۲۶']);
  });

  it('uses Jalali labels for exact day buckets', () => {
    expect(categoriesFor('day')).toEqual(['۲۶ فروردین']);
  });
});
