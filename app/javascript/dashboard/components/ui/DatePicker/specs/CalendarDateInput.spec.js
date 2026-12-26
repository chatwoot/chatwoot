import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import { setCalendarLocale } from 'shared/helpers/calendar';
import CalendarDateInput from '../components/CalendarDateInput.vue';

const locale = ref('en');
const mountInput = props =>
  mount(CalendarDateInput, {
    props: { calendarType: 'start', ...props },
    global: { mocks: { $t: key => key } },
  });
const type = (input, text) => {
  input.element.value = text;
  return input.trigger('input');
};

describe('CalendarDateInput', () => {
  beforeEach(() => {
    locale.value = 'fa';
    setCalendarLocale(locale);
  });

  afterEach(() => {
    locale.value = 'en';
  });

  it('keeps the typed text until the field loses focus', async () => {
    const wrapper = mountInput({ dateValue: new Date(2026, 11, 25) });
    const input = wrapper.get('input');
    expect(input.element.value).toBe('۱۴۰۵/۱۰/۰۴');

    await type(input, '۴ دی ۱۴۰۴');
    const typed = wrapper.emitted('update').at(-1)[0];
    expect(typed).toEqual(new Date(2025, 11, 25));
    await wrapper.setProps({ dateValue: typed });
    expect(input.element.value).toBe('۴ دی ۱۴۰۴');

    await input.trigger('blur');
    expect(input.element.value).toBe('۱۴۰۴/۱۰/۰۴');
  });

  it('shows the last valid date again after a mistyped one', async () => {
    const wrapper = mountInput({ dateValue: new Date(2026, 11, 25) });
    const input = wrapper.get('input');
    await type(input, '۱۴۰۵/۱۳/۱');
    expect(wrapper.emitted('update')).toBeUndefined();

    await input.trigger('blur');
    expect(input.element.value).toBe('۱۴۰۵/۱۰/۰۴');
  });

  it('reports a range that ends before it starts', async () => {
    const [earlier, later] = [new Date(2026, 11, 20), new Date(2026, 11, 25)];
    const errorOf = async props => {
      const wrapper = mountInput(props);
      await wrapper.get('input').trigger('keypress', { key: 'Enter' });
      return wrapper.emitted('error')?.[0][0];
    };
    expect(await errorOf({ dateValue: later, compareDate: earlier })).toBe(
      'DATE_PICKER.ERRORS.START_AFTER_END'
    );
    expect(
      await errorOf({
        calendarType: 'end',
        dateValue: earlier,
        compareDate: later,
      })
    ).toBe('DATE_PICKER.ERRORS.END_BEFORE_START');
    expect(
      await errorOf({ dateValue: earlier, compareDate: later })
    ).toBeUndefined();
  });

  it('reads the date format of the browser in other languages', async () => {
    locale.value = 'en';
    const wrapper = mountInput({ dateValue: new Date(2026, 11, 25) });
    const input = wrapper.get('input');
    expect(input.element.value).toBe('12/25/2026');

    await type(input, '12/26/2026');
    expect(wrapper.emitted('update').at(-1)[0]).toEqual(new Date(2026, 11, 26));
  });
});
