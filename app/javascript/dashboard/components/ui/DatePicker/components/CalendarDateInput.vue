<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { parse, isValid, isAfter, isBefore } from 'date-fns';
import { isPersian } from 'shared/helpers/calendar';
import {
  formatNumericDate,
  parsePersianDate,
} from 'dashboard/helper/calendarMonths';
import {
  getIntlDateFormatForLocale,
  CALENDAR_TYPES,
} from '../helpers/DatePickerHelper';

const props = defineProps({
  calendarType: {
    type: String,
    default: '',
  },
  dateValue: Date,
  compareDate: Date,
  isDisabled: Boolean,
});

const emit = defineEmits(['update', 'validate', 'error']);

const { t } = useI18n();
const { START_CALENDAR, END_CALENDAR } = CALENDAR_TYPES;

const dateFormat = computed(() =>
  isPersian()
    ? formatNumericDate(new Date())
    : getIntlDateFormatForLocale()?.toUpperCase()
);

// Persian text stays as it is typed until the field loses focus. Rewriting it after every
// key would turn «۴ دی» into a date before its year is there.
const typed = ref(null);

const localDateValue = computed({
  get: () => {
    if (typed.value !== null) return typed.value;
    if (!props.dateValue) return '';
    return isPersian()
      ? formatNumericDate(props.dateValue)
      : props.dateValue.toLocaleDateString(navigator.language);
  },
  set: newValue => {
    if (isPersian()) typed.value = newValue;
    const parsedDate = isPersian()
      ? parsePersianDate(newValue)
      : parse(newValue, getIntlDateFormatForLocale(), new Date());
    if (isValid(parsedDate)) {
      emit('update', parsedDate);
    }
  },
});

const validateDate = () => {
  if (!isValid(props.dateValue)) {
    emit(
      'error',
      t('DATE_PICKER.ERRORS.INVALID_DATE', { format: dateFormat.value })
    );
    return;
  }

  const { calendarType, compareDate, dateValue } = props;
  const isStartCalendar = calendarType === START_CALENDAR;
  const isEndCalendar = calendarType === END_CALENDAR;

  if (compareDate && isStartCalendar && isAfter(dateValue, compareDate)) {
    emit('error', t('DATE_PICKER.ERRORS.START_AFTER_END'));
  } else if (compareDate && isEndCalendar && isBefore(dateValue, compareDate)) {
    emit('error', t('DATE_PICKER.ERRORS.END_BEFORE_START'));
  } else {
    emit('validate', dateValue);
  }
};
</script>

<template>
  <div class="h-[82px] flex flex-col items-start px-5 gap-1.5 pt-4 w-full">
    <span class="text-sm font-medium text-n-slate-12">
      {{
        calendarType === START_CALENDAR
          ? $t('DATE_PICKER.DATE_RANGE_INPUT.START')
          : $t('DATE_PICKER.DATE_RANGE_INPUT.END')
      }}
    </span>
    <input
      v-model="localDateValue"
      type="text"
      class="!text-sm !mb-0 disabled:!outline-n-strong"
      :placeholder="dateFormat"
      :disabled="isDisabled"
      @keypress.enter="validateDate"
      @blur="typed = null"
    />
  </div>
</template>
