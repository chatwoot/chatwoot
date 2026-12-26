import { mount } from '@vue/test-utils';
import { h, ref } from 'vue';
import { setCalendarLocale } from 'shared/helpers/calendar';
import DateInput from '../DateInput.vue';

const locale = ref('en');
const mountInput = (props, attrs) =>
  mount(DateInput, { props, attrs, global: { mocks: { $t: key => key } } });
const lastValue = wrapper => wrapper.emitted('update:modelValue').at(-1)[0];

describe('DateInput', () => {
  beforeEach(() => {
    HTMLElement.prototype.showPopover = vi.fn();
    setCalendarLocale(locale);
  });

  afterEach(() => {
    locale.value = 'en';
    delete HTMLElement.prototype.showPopover;
  });

  it('is the date input of the browser in other languages', async () => {
    const wrapper = mountInput(
      { modelValue: '2026-12-25', min: '2026-12-01' },
      { class: 'h-8' }
    );
    const input = wrapper.get('input');
    expect(input.attributes()).toMatchObject({
      type: 'date',
      min: '2026-12-01',
      class: 'h-8',
    });
    expect(input.element.value).toBe('2026-12-25');

    await input.setValue('2026-12-26');
    expect(lastValue(wrapper)).toBe('2026-12-26');
  });

  describe('in Persian', () => {
    beforeEach(() => {
      locale.value = 'fa';
    });

    it('shows and reads a Solar Hijri date but keeps the ISO value', async () => {
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      const input = wrapper.get('input');
      expect(input.element.value).toBe('۱۴۰۵/۱۰/۰۴');

      await input.setValue('1405/10/05');
      expect(lastValue(wrapper)).toBe('2026-12-26');
    });

    it('goes back to the last valid date after a mistyped one', async () => {
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      const input = wrapper.get('input');
      await input.setValue('1404/12/30');

      expect(wrapper.emitted('update:modelValue')).toBeUndefined();
      expect(input.element.value).toBe('۱۴۰۵/۱۰/۰۴');
    });

    it('keeps what is typed while the calendar opens and closes', async () => {
      const wrapper = mountInput({ modelValue: '' });
      const input = wrapper.get('input');
      await input.trigger('click');
      input.element.value = '۱۴۰۵/۹/۱';
      await input.trigger('input');
      await input.trigger('keydown', { key: 'Enter' });
      expect(wrapper.find('[popover]').exists()).toBe(false);
      expect(input.element.value).toBe('۱۴۰۵/۹/۱');

      await input.trigger('change');
      expect(lastValue(wrapper)).toBe('2026-11-22');
    });

    it('clears the value with the text', async () => {
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      await wrapper.get('input').setValue('');
      expect(lastValue(wrapper)).toBe('');
    });

    it('picks a day from a month that starts the week on Saturday', async () => {
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      await wrapper.get('input').trigger('click');
      await vi.waitFor(() =>
        expect(HTMLElement.prototype.showPopover).toHaveBeenCalled()
      );

      const panel = wrapper.get('[popover]');
      expect(panel.text()).toContain('دی');
      expect(panel.text()).toContain('شیدسچپج');
      const days = panel.findAll('.cursor-pointer');
      // 1 Dey 1405 is a Tuesday, so three days of Azar come first.
      expect(days.slice(2, 4).map(day => day.text())).toEqual(['۳۰', '۱']);

      await days[4].trigger('click');
      expect(lastValue(wrapper)).toBe('2026-12-23');
    });

    it('does not submit the form around it with its buttons', async () => {
      const onSubmit = vi.fn(event => event.preventDefault());
      const wrapper = mount(() => h('form', { onSubmit }, h(DateInput)), {
        attachTo: document.body,
      });
      const press = index =>
        wrapper.findAll('[popover] button').at(index).trigger('click');
      await wrapper.get('input').trigger('click');
      await press(0); // previous month
      await press(-1); // next month
      await press(2); // year view
      await press(-1); // a year, which opens the months
      await press(-1); // a month, which opens the days
      expect(wrapper.find('[popover] .cursor-pointer').exists()).toBe(true);
      expect(onSubmit).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('closes only the calendar with the first Escape', async () => {
      const wrapper = mount(DateInput, { attachTo: document.body });
      const onKeydown = vi.fn();
      document.addEventListener('keydown', onKeydown);
      const input = wrapper.get('input');
      await input.trigger('click');
      await input.trigger('keydown', { key: 'Escape' });
      expect(wrapper.find('[popover]').exists()).toBe(false);
      expect(onKeydown).not.toHaveBeenCalled();

      await input.trigger('keydown', { key: 'Escape' });
      expect(onKeydown).toHaveBeenCalledOnce();
      document.removeEventListener('keydown', onKeydown);
      wrapper.unmount();
    });

    it('opens with the arrow key and closes with a click outside', async () => {
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      await wrapper.get('input').trigger('keydown', { key: 'ArrowDown' });
      const panel = wrapper.get('[popover]');

      await panel.trigger('toggle', { newState: 'closed' });
      expect(wrapper.find('[popover]').exists()).toBe(false);
    });

    it('stays in the page until the click on a day is over', async () => {
      HTMLElement.prototype.hidePopover = vi.fn();
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      await wrapper.get('input').trigger('click');
      const panel = wrapper.get('[popover]');
      await panel.findAll('.cursor-pointer')[4].trigger('click');
      expect(HTMLElement.prototype.hidePopover).toHaveBeenCalled();
      expect(wrapper.find('[popover]').exists()).toBe(true);

      await panel.trigger('toggle', { newState: 'closed' });
      expect(wrapper.find('[popover]').exists()).toBe(false);
      delete HTMLElement.prototype.hidePopover;
    });

    it('works in a browser without popovers', async () => {
      delete HTMLElement.prototype.showPopover;
      const wrapper = mountInput({ modelValue: '2026-12-25' });
      await wrapper.get('input').trigger('click');
      await wrapper.findAll('[popover] .cursor-pointer')[4].trigger('click');

      expect(lastValue(wrapper)).toBe('2026-12-23');
      expect(wrapper.find('[popover]').exists()).toBe(false);
    });

    it('keeps the time and stays inside the limits', async () => {
      const wrapper = mountInput({
        modelValue: '2026-12-25T10:15',
        type: 'datetime-local',
        min: '2026-12-25T09:00',
      });
      const [date, time] = wrapper.findAll('input');
      expect(time.element.value).toBe('10:15');

      await date.setValue('۱۴۰۵/۱۰/۱۰');
      expect(lastValue(wrapper)).toBe('2026-12-31T10:15');
      await time.setValue('08:00');
      expect(lastValue(wrapper)).toBe('2026-12-31T08:00');
      await date.setValue('۱۴۰۵/۱۰/۰۱');
      expect(lastValue(wrapper)).toBe('2026-12-25T09:00');
    });
  });
});
