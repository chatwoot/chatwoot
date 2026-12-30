import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { formatTime } from '@chatwoot/utils';
import { setCalendarLocale } from 'shared/helpers/calendar';
import { useAlert } from 'dashboard/composables';
import ReportContainer from '../ReportContainer.vue';

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/composables/useReportMetrics', () => ({
  useReportMetrics: () => ({
    calculateTrend: () => 0,
    isAverageMetricType: key =>
      ['avg_first_response_time', 'avg_resolution_time', 'reply_time'].includes(
        key
      ),
  }),
}));

describe('ReportContainer.vue', () => {
  const mountComponent = ({
    dataPoint = { value: 2, timestamp: 1621103400 },
    data,
    reportKey = 'conversations_count',
    role = 'administrator',
    period = 'day',
  } = {}) =>
    shallowMount(ReportContainer, {
      props: {
        from: 1621103400,
        to: 1621621800,
        groupBy: { period },
        reportType: 'inbox',
        selectedItemId: 1,
        businessHours: true,
        reportKeys: {
          CONVERSATIONS: reportKey,
        },
      },
      global: {
        mocks: {
          $t: (key, params) =>
            params?.count === undefined ? key : `${key}:${params.count}`,
          $store: {
            getters: {
              getAccountReports: {
                isFetching: {
                  [reportKey]: false,
                },
                data: {
                  [reportKey]: data || [dataPoint],
                },
              },
              getCurrentRole: role,
            },
          },
        },
        stubs: {
          ChartStats: true,
          ReportDrilldownDrawer: {
            name: 'ReportDrilldownDrawer',
            props: [
              'open',
              'metric',
              'metricName',
              'bucketLabel',
              'bucketTimestamp',
              'bucketValue',
              'isAverageMetric',
              'from',
              'to',
              'type',
              'id',
              'groupBy',
              'businessHours',
              'canPrev',
              'canNext',
            ],
            emits: ['navigate', 'close'],
            template: '<div />',
          },
          BarChart: {
            name: 'BarChart',
            props: [
              'data',
              'formatValue',
              'pointDescription',
              'yStepSize',
              'clickable',
            ],
            emits: ['itemClick'],
            template:
              '<button data-test-id="bar-chart" @click="$emit(\'itemClick\', { item: data.series[0].data[0], pointIndex: 0 })" />',
          },
        },
      },
    });

  afterEach(() => {
    vi.clearAllMocks();
  });

  it('opens a drilldown request with report context when a non-zero bar is clicked', async () => {
    const wrapper = mountComponent();

    await wrapper.find('[data-test-id="bar-chart"]').trigger('click');

    const drawer = wrapper.findComponent({ name: 'ReportDrilldownDrawer' });
    expect(drawer.props('open')).toBe(true);
    expect(drawer.props()).toMatchObject({
      metric: 'conversations_count',
      metricName: 'REPORT.METRICS.CONVERSATIONS.NAME',
      bucketLabel: '15-May',
      bucketTimestamp: 1621103400,
      from: 1621103400,
      to: 1621621800,
      type: 'inbox',
      id: 1,
      groupBy: 'day',
      businessHours: true,
    });
  });

  it('shows an alert and does not open drilldown for non-admin users', async () => {
    const wrapper = mountComponent({ role: 'agent' });

    await wrapper.find('[data-test-id="bar-chart"]').trigger('click');

    expect(useAlert).toHaveBeenCalledWith('REPORT.DRILLDOWN.ADMIN_ONLY');
    expect(
      wrapper.findComponent({ name: 'ReportDrilldownDrawer' }).props('open')
    ).toBe(false);
  });

  it('does not open drilldown for zero-value count bars', async () => {
    const wrapper = mountComponent({
      dataPoint: { value: 0, timestamp: 1621103400 },
    });

    await wrapper.find('[data-test-id="bar-chart"]').trigger('click');

    expect(
      wrapper.findComponent({ name: 'ReportDrilldownDrawer' }).props('open')
    ).toBe(false);
  });

  it('opens average metric drilldown when the bucket has contributing records', async () => {
    const wrapper = mountComponent({
      reportKey: 'avg_first_response_time',
      dataPoint: { value: 90, count: 2, timestamp: 1621103400 },
    });

    await wrapper.find('[data-test-id="bar-chart"]').trigger('click');

    const drawer = wrapper.findComponent({ name: 'ReportDrilldownDrawer' });
    expect(drawer.props('open')).toBe(true);
    expect(drawer.props()).toMatchObject({
      metric: 'avg_first_response_time',
      bucketTimestamp: 1621103400,
    });
  });

  it('uses semantic duration steps only for average metrics', () => {
    const descriptionMetrics = [
      [
        'avg_first_response_time',
        'REPORT.METRICS.FIRST_RESPONSE_TIME.TOOLTIP_DESCRIPTION:2',
      ],
      [
        'avg_resolution_time',
        'REPORT.METRICS.RESOLUTION_TIME.TOOLTIP_DESCRIPTION:2',
      ],
      ['reply_time', 'REPORT.METRICS.REPLY_TIME.TOOLTIP_DESCRIPTION:2'],
    ];

    descriptionMetrics.forEach(([reportKey, expectedDescription]) => {
      const wrapper = mountComponent({
        reportKey,
        dataPoint: { value: 50000, count: 2, timestamp: 1621103400 },
      });
      const chart = wrapper.findComponent({ name: 'BarChart' });

      expect(chart.props('formatValue')(50000, { count: 2 })).toBe(
        formatTime(50000)
      );
      expect(chart.props('pointDescription')({ count: 2 })).toBe(
        expectedDescription
      );
      if (reportKey === 'reply_time') {
        expect(chart.props('data').series[0].label).toBe(
          'REPORT.METRICS.REPLY_TIME.TOOLTIP_LABEL'
        );
      }
    });

    const resolutionWrapper = mountComponent({
      reportKey: 'avg_resolution_time',
      dataPoint: { value: 50000, count: 2, timestamp: 1621103400 },
    });
    const durationChart = resolutionWrapper.findComponent({ name: 'BarChart' });

    expect(durationChart.props('formatValue')(0)).toBe('0');
    expect(
      durationChart.props('yStepSize')({
        min: 0,
        max: 50000,
        values: [50000],
        tickCount: 5,
      })
    ).toBe(10800);

    const countWrapper = mountComponent();
    expect(
      countWrapper.findComponent({ name: 'BarChart' }).props('yStepSize')
    ).toBeUndefined();
    expect(
      countWrapper.findComponent({ name: 'BarChart' }).props('pointDescription')
    ).toBeUndefined();
  });

  it('navigates to adjacent drillable buckets within the report range', async () => {
    const wrapper = mountComponent({
      data: [
        { value: 2, timestamp: 1621103400 },
        { value: 0, timestamp: 1621189800 },
        { value: 5, timestamp: 1621276200 },
      ],
    });

    await wrapper.find('[data-test-id="bar-chart"]').trigger('click');

    const drawer = wrapper.findComponent({ name: 'ReportDrilldownDrawer' });
    // Opened on the first bucket: no previous, but a later drillable bucket exists.
    expect(drawer.props('bucketTimestamp')).toBe(1621103400);
    expect(drawer.props('canPrev')).toBe(false);
    expect(drawer.props('canNext')).toBe(true);

    // Skips the zero-value middle bucket and lands on the last drillable one.
    drawer.vm.$emit('navigate', 1);
    await wrapper.vm.$nextTick();

    expect(drawer.props('bucketTimestamp')).toBe(1621276200);
    expect(drawer.props('canPrev')).toBe(true);
    expect(drawer.props('canNext')).toBe(false);
  });

  it.each([
    ['day', [2026, 11, 2], '۱۱ آذر'],
    ['week', [2026, 10, 28], '۷ آذر - ۱۳ آذر'],
    // The first week of a report that starts on a Tuesday
    ['week', [2026, 11, 1], '۷ آذر - ۱۳ آذر'],
    ['month', [2026, 10, 22], 'آذر'],
    ['month', [2025, 10, 22], 'آذر ۱۴۰۴'],
    ['year', [2026, 2, 21], '۱۴۰۵'],
  ])('labels the bars of a %s report in Persian', (period, start, label) => {
    vi.useFakeTimers().setSystemTime(new Date(2026, 11, 25)); // 4 Dey 1405
    const locale = ref('fa');
    setCalendarLocale(locale);
    const wrapper = mountComponent({
      period,
      dataPoint: { value: 2, timestamp: new Date(...start).getTime() / 1000 },
    });
    const { categories } = wrapper.vm.getChartData({
      KEY: 'conversations_count',
    });
    expect(categories).toEqual([label]);
    locale.value = 'en';
    vi.useRealTimers();
  });
});
