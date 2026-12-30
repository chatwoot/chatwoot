<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  monthName,
  yearName,
  setCalendarMonth,
  getCalendarMonthIndex,
  CALENDAR_TYPES,
  CALENDAR_PERIODS,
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

const emit = defineEmits(['selectMonth', 'prev', 'next', 'setView']);
const { locale } = useI18n();
const { START_CALENDAR } = CALENDAR_TYPES;
const { YEAR } = CALENDAR_PERIODS;

const currentViewDate = computed(() =>
  props.calendarType === START_CALENDAR
    ? props.startCurrentDate
    : props.endCurrentDate
);

const months = computed(() =>
  Array.from({ length: 12 }, (_, index) =>
    monthName(setCalendarMonth(new Date(), index, locale?.value), locale?.value)
  )
);

const activeMonthIndex = computed(() =>
  getCalendarMonthIndex(currentViewDate.value, locale?.value)
);

const setViewMode = (type, mode) => {
  emit('setView', type, mode);
};

const onClickPrev = () => {
  emit('prev');
};

const onClickNext = () => {
  emit('next');
};

const selectMonth = index => {
  emit('selectMonth', index);
};
</script>

<template>
  <div class="flex flex-col w-full gap-2 max-h-[312px]">
    <CalendarAction
      :view-mode="YEAR"
      :calendar-type="calendarType"
      :button-label="yearName(currentViewDate, locale)"
      @set-view="setViewMode"
      @prev="onClickPrev"
      @next="onClickNext"
    />

    <div class="grid w-full grid-cols-3 gap-x-3 gap-y-2 auto-rows-[61px]">
      <button
        v-for="(month, index) in months"
        :key="index"
        class="p-2 text-sm font-medium text-center text-n-slate-12 w-[92px] h-10 rounded-lg py-2.5 px-2"
        :class="{
          'bg-n-brand text-white hover:bg-n-blue-10':
            index === activeMonthIndex,
          'hover:bg-n-alpha-2 dark:hover:bg-n-solid-3':
            index !== activeMonthIndex,
        }"
        @click.stop="selectMonth(index)"
      >
        {{ month }}
      </button>
    </div>
  </div>
</template>
