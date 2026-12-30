import { shallowMount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import DatePicker from '../DatePicker.vue';
import DatePickerButton from '../components/DatePickerButton.vue';

describe('DatePicker configured locales', () => {
  it.each([
    ['pt_BR', 'pt-BR'],
    ['zh_CN', 'zh-CN'],
    ['fa', 'fa'],
  ])(
    'normalizes %s before building the month-to-date formatter',
    (configuredLocale, expectedLocale) => {
      const i18n = createI18n({
        legacy: false,
        locale: configuredLocale,
        fallbackLocale: 'en',
        messages: { en: {}, [configuredLocale]: {} },
      });

      const wrapper = shallowMount(DatePicker, {
        props: { rangeType: 'monthToDate' },
        global: { plugins: [i18n] },
      });

      // The picker starts its caption from the initial last-7-days range.
      const initialStartDate = new Date();
      initialStartDate.setDate(initialStartDate.getDate() - 6);
      const expected = new Intl.DateTimeFormat(expectedLocale, {
        month: 'long',
        calendar: expectedLocale === 'fa' ? 'persian' : 'gregory',
      }).format(initialStartDate);

      expect(
        wrapper.getComponent(DatePickerButton).props('navigationLabel')
      ).toBe(expected);
      wrapper.unmount();
    }
  );
});
