<script setup>
import { computed, nextTick, ref } from 'vue';
import { format, isValid, parseISO } from 'date-fns';
import { isPersian } from 'shared/helpers/calendar';
import {
  addMonths,
  addYears,
  formatNumericDate,
  parsePersianDate,
  setMonth,
  setYear,
  startOfMonth,
} from 'dashboard/helper/calendarMonths';
import { useDropdownPosition } from 'dashboard/composables/useDropdownPosition';
import { CALENDAR_PERIODS } from './helpers/DatePickerHelper';
import CalendarMonth from './components/CalendarMonth.vue';
import CalendarWeek from './components/CalendarWeek.vue';
import CalendarYear from './components/CalendarYear.vue';

// The browser's own date input always shows the Gregorian calendar, so Persian gets a text
// field with a Solar Hijri calendar. Both take and return the same ISO value.
const props = defineProps({
  type: {
    type: String,
    default: 'date',
    validator: value => ['date', 'datetime-local'].includes(value),
  },
  min: { type: String, default: undefined },
  max: { type: String, default: undefined },
  disabled: { type: Boolean, default: false },
});

defineOptions({ inheritAttrs: false });

const modelValue = defineModel({ type: String, default: '' });

const { WEEK, MONTH, YEAR } = CALENDAR_PERIODS;
const ISO_DATE = 'yyyy-MM-dd';

const inputRef = ref(null);
const panelRef = ref(null);
const isOpen = ref(false);
const view = ref(WEEK);
const month = ref(new Date());
// What is being typed. Opening or closing the calendar renders the field again and must not undo it.
const typed = ref(null);

const { fixedPosition } = useDropdownPosition(inputRef, panelRef, isOpen, {
  align: 'start',
});

const hasTime = computed(() => props.type === 'datetime-local');
const selected = computed(() => {
  const date = parseISO(String(modelValue.value ?? ''));
  return isValid(date) ? date : null;
});
const text = computed(() =>
  selected.value ? formatNumericDate(selected.value) : ''
);
const time = computed(() =>
  selected.value ? format(selected.value, 'HH:mm') : ''
);

// ISO values sort as text, so the limits need no conversion.
const update = (date, timeOfDay) => {
  let value = format(date, ISO_DATE);
  if (hasTime.value) value += `T${timeOfDay || format(new Date(), 'HH:mm')}`;
  if (props.min && value < props.min) value = props.min;
  if (props.max && value > props.max) value = props.max;
  modelValue.value = value;
};

const isOutOfRange = day => {
  const date = format(day, ISO_DATE);
  return (
    date < (props.min || '').slice(0, 10) ||
    (Boolean(props.max) && date > props.max.slice(0, 10))
  );
};

const open = async () => {
  month.value = startOfMonth(selected.value || new Date());
  view.value = WEEK;
  isOpen.value = true;
  await nextTick();
  // Older browsers without popovers, which the widget still meets, show it in place.
  panelRef.value?.showPopover?.();
};

// The toggle event of a popover removes it after the click that closed it. Removed any earlier,
// that click would count as one outside the form around the field.
const close = () => {
  if (panelRef.value?.hidePopover) panelRef.value.hidePopover();
  else isOpen.value = false;
};

// Like the browser's own picker, the first Escape closes the calendar, not the window around it.
const onEscape = event => {
  if (isOpen.value) event.stopPropagation();
  close();
};

const selectDay = day => {
  typed.value = null;
  update(day, time.value);
  close();
};

const selectMonth = index => {
  month.value = setMonth(month.value, index);
  view.value = WEEK;
};

const selectYear = year => {
  month.value = setYear(month.value, year);
  view.value = MONTH;
};

const onType = event => {
  const date = parsePersianDate(event.target.value);
  if (!event.target.value.trim()) modelValue.value = '';
  else if (isValid(date)) update(date, time.value);
  // Also brings the last valid date back after a mistyped one.
  typed.value = null;
};

defineExpose({ focus: () => inputRef.value?.focus() });
</script>

<template>
  <input
    v-if="!isPersian()"
    v-bind="$attrs"
    ref="inputRef"
    v-model="modelValue"
    :type="type"
    :min="min"
    :max="max"
    :disabled="disabled"
  />
  <template v-else>
    <input
      v-bind="$attrs"
      ref="inputRef"
      type="text"
      inputmode="numeric"
      autocomplete="off"
      :value="typed ?? text"
      :placeholder="formatNumericDate(new Date())"
      :disabled="disabled"
      @input="typed = $event.target.value"
      @change="onType"
      @click="open"
      @keydown.down.prevent="open"
      @keydown.enter="close"
      @keydown.tab="close"
      @keydown.esc="onEscape"
    />
    <input
      v-if="hasTime"
      v-bind="$attrs"
      :id="undefined"
      type="time"
      :value="time"
      :disabled="disabled || !selected"
      @change="update(selected, $event.target.value)"
    />
    <div
      v-if="isOpen"
      ref="panelRef"
      popover
      class="inset-auto m-0 p-4 border-0 rounded-xl shadow-xl outline outline-1 outline-n-container bg-n-solid-2 text-n-slate-12"
      :class="fixedPosition.class"
      :style="fixedPosition.style"
      @mousedown.prevent
      @toggle="isOpen = $event.newState === 'open'"
    >
      <CalendarYear
        v-if="view === YEAR"
        :start-current-date="month"
        @select-year="selectYear"
      />
      <CalendarMonth
        v-else-if="view === MONTH"
        :start-current-date="month"
        @select-month="selectMonth"
        @set-view="(_, period) => (view = period)"
        @prev="month = addYears(month, -1)"
        @next="month = addYears(month, 1)"
      />
      <CalendarWeek
        v-else
        :current-date="new Date()"
        :start-current-date="month"
        :selected-start-date="selected"
        :selected-end-date="selected"
        :is-day-disabled="isOutOfRange"
        @select-date="selectDay"
        @set-view="(_, period) => (view = period)"
        @prev="month = addMonths(month, -1)"
        @next="month = addMonths(month, 1)"
      />
    </div>
  </template>
</template>
