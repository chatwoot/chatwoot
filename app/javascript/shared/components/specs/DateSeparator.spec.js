import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';

import DateSeparator from '../DateSeparator.vue';

describe('DateSeparator', () => {
  let store = null;
  let actions = null;
  let modules = null;
  let dateSeparator = null;

  beforeEach(() => {
    actions = {};

    modules = {
      auth: {
        namespaced: true,
        getters: {
          'appConfig/darkMode': () => 'light',
        },
      },
    };

    store = createStore({
      modules,
      actions,
    });

    dateSeparator = shallowMount(DateSeparator, {
      global: {
        plugins: [store],
        mocks: {
          $t: msg => msg, // Mocking $t function for translations
        },
      },
      props: {
        date: 'Nov 18, 2019',
      },
    });
  });

  it('date separator snapshot', () => {
    expect(dateSeparator.vm).toBeTruthy();
    expect(dateSeparator.element).toMatchSnapshot();
  });
});

describe('DateSeparator with parseable date keys', () => {
  const localISO = date =>
    `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(
      date.getDate()
    ).padStart(2, '0')}`;

  const mountSeparator = date =>
    shallowMount(DateSeparator, {
      props: { date },
      global: { mocks: { $t: msg => msg } },
    });

  afterEach(() => {
    document.documentElement.lang = 'en';
  });

  it('shows localized Today/Yesterday labels for Persian widgets', () => {
    document.documentElement.lang = 'fa';
    const today = new Date();
    const yesterday = new Date(today);
    yesterday.setDate(today.getDate() - 1);

    expect(mountSeparator(localISO(today)).text()).toBe('TODAY');
    expect(mountSeparator(localISO(yesterday)).text()).toBe('YESTERDAY');
  });

  it('shows a Jalali date for older Persian messages', () => {
    document.documentElement.lang = 'fa';
    expect(mountSeparator('2020-01-02').text()).toBe('۱۲ دی ۱۳۹۸');
  });

  it('shows a localized Gregorian date for older English messages', () => {
    document.documentElement.lang = 'en';
    expect(mountSeparator('2020-01-02').text()).toBe('Jan 02, 2020');
  });
});
