import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { setCalendarLocale } from 'shared/helpers/calendar';
import RangeSelector from '../RangeSelector.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const locale = ref('en');
const ranges = statsStartDate =>
  shallowMount(RangeSelector, {
    props: { statsStartDate, modelValue: 'this_month' },
  })
    .vm.menuItems.map(({ value }) => value)
    .filter(value => /week|month/.test(value));

describe('RangeSelector', () => {
  beforeEach(() => {
    vi.useFakeTimers().setSystemTime(new Date(2026, 11, 25, 12)); // 4 Dey 1405
    setCalendarLocale(locale);
  });

  afterEach(() => {
    locale.value = 'en';
    vi.useRealTimers();
  });

  it('offers the periods that began after the stats did', () => {
    expect(ranges(new Date(2026, 11, 1))).toEqual([
      'this_week',
      'last_week',
      'this_month',
    ]);
    expect(ranges(new Date(2026, 11, 20))).toEqual(['this_week']);
  });

  it('counts Solar Hijri weeks and months for Persian', () => {
    locale.value = 'fa';
    expect(ranges(new Date(2026, 10, 22))).toEqual([
      'this_week',
      'last_week',
      'this_month',
      'last_month',
    ]);
    expect(ranges(new Date(2026, 11, 20))).toEqual(['this_month']);
  });
});
