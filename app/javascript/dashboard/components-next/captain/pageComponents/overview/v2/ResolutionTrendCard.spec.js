import { shallowMount } from '@vue/test-utils';
import ResolutionTrendCard from './ResolutionTrendCard.vue';

const mocks = vi.hoisted(() => ({
  locale: { value: 'en' },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: mocks.locale }),
}));

const trend = {
  buckets: [
    {
      starts_on: '2026-11-30',
      ends_on: '2026-12-06',
      conversations_handled: 12,
      resolved_by_captain: 9,
      current_resolution_rate: 75,
      previous_starts_on: '2026-11-23',
      previous_ends_on: '2026-11-29',
      previous_resolution_rate: 60,
    },
  ],
};

describe('ResolutionTrendCard', () => {
  it('formats bucket and comparison dates for an underscore locale such as pt_BR', () => {
    mocks.locale.value = 'pt_BR';
    const wrapper = shallowMount(ResolutionTrendCard, { props: { trend } });

    expect(wrapper.vm.countChartData.categories).toHaveLength(1);
    expect(wrapper.vm.countChartData.categories[0]).toMatch(/30.* - /);
    const [current, previous] = wrapper.vm.rateChartData.series;
    expect(current.data[0].description).toMatch(/30/);
    expect(previous.data[0].description).toMatch(/23/);
    wrapper.unmount();
  });
});
