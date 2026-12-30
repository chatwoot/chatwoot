import { shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import { setCalendarLocale } from 'shared/helpers/calendar';
import ActiveFilterPreview from './ActiveFilterPreview.vue';

const locale = ref('en');

const preview = values =>
  shallowMount(ActiveFilterPreview, {
    props: {
      appliedFilters: [
        { attributeKey: 'created_at', filterOperator: 'is_less_than', values },
      ],
    },
  })
    .get('[title]')
    .text();

describe('ActiveFilterPreview', () => {
  beforeEach(() => setCalendarLocale(locale));
  afterEach(() => {
    locale.value = 'en';
  });

  it('shows a date filter in the calendar of the language', () => {
    expect(preview(['2026-12-22'])).toBe('2026-12-22');

    locale.value = 'fa';
    expect(preview(['2026-12-22'])).toBe('۱۴۰۵/۱۰/۰۱');
    expect(preview('2026-12-22')).toBe('۱۴۰۵/۱۰/۰۱');
  });

  it('leaves other values as they are in Persian', () => {
    locale.value = 'fa';
    expect(preview('1405-10-01')).toBe('1405-10-01');
    expect(preview([{ name: 'ساناز' }, 'open'])).toBe('ساناز, open');
  });
});
