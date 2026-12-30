<script setup>
import { ref, computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  getCalendarYear,
  formatCalendarYearLabel,
  CALENDAR_TYPES,
} from '../helpers/DatePickerHelper';

import CalendarAction from './CalendarAction.vue';

const props = defineProps({
  calendarType: {
    type: String,
    default: 'start',
  },
  startCurrentDate: Date,
  endCurrentDate: Date,
});

const emit = defineEmits(['selectYear']);

const { locale } = useI18n();
const { START_CALENDAR } = CALENDAR_TYPES;

const currentViewDate = computed(() =>
  props.calendarType === START_CALENDAR
    ? props.startCurrentDate
    : props.endCurrentDate
);

const calculateStartYear = date => {
  const year = getCalendarYear(date, locale?.value);
  return year - (year % 10); // Align with the beginning of a decade
};

const startYear = ref(calculateStartYear(currentViewDate.value));

watch(
  [() => getCalendarYear(currentViewDate.value, locale?.value), locale],
  () => {
    startYear.value = calculateStartYear(currentViewDate.value);
  }
);

const years = computed(() =>
  Array.from({ length: 10 }, (_, i) => startYear.value + i)
);

const firstYear = computed(() => years.value[0]);
const lastYear = computed(() => years.value[years.value.length - 1]);

const activeYear = computed(() =>
  getCalendarYear(currentViewDate.value, locale?.value)
);

const onClickPrev = () => {
  startYear.value -= 10;
};

const onClickNext = () => {
  startYear.value += 10;
};

const selectYear = year => {
  emit('selectYear', year);
};
</script>

<template>
  <div class="flex flex-col w-full gap-2 max-h-[312px]">
    <CalendarAction
      :calendar-type="calendarType"
      :button-label="`${formatCalendarYearLabel(firstYear, locale)} - ${formatCalendarYearLabel(lastYear, locale)}`"
      @prev="onClickPrev"
      @next="onClickNext"
    />

    <div class="grid grid-cols-2 gap-x-3 gap-y-2 w-full auto-rows-[47px]">
      <button
        v-for="year in years"
        :key="year"
        class="p-2 text-sm font-medium text-center text-n-slate-12 w-[144px] h-10 rounded-lg py-2.5 px-2"
        :class="{
          'bg-n-brand text-white hover:bg-n-blue-10': year === activeYear,
          'hover:bg-n-alpha-2 dark:hover:bg-n-solid-3': year !== activeYear,
        }"
        @click.stop="selectYear(year)"
      >
        {{ formatCalendarYearLabel(year, locale) }}
      </button>
    </div>
  </div>
</template>
