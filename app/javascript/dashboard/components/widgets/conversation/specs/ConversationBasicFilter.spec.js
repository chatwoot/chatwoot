import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import { createStore } from 'vuex';
import wootConstants from 'dashboard/constants/globals';
import DropdownSection from 'dashboard/components-next/dropdown-menu/base/DropdownSection.vue';
import ConversationBasicFilter from '../ConversationBasicFilter.vue';

vi.mock('@vueuse/core', async importOriginal => {
  const core = await importOriginal();
  return {
    ...core,
    useToggle: initial => {
      const value = ref(initial);
      const toggle = (next = !value.value) => {
        value.value = next;
      };
      return [value, toggle];
    },
  };
});

const { SORT_BY_TYPE } = wootConstants;
const SORT_BUTTON = '[aria-label="CHAT_LIST.SORT_TOOLTIP_LABEL"]';
const LAST_MESSAGE = 'CHAT_LIST.SORT_MENU.GROUPS.LAST_MESSAGE';
const MOST_RECENT = 'CHAT_LIST.SORT_MENU.ORDERS.MOST_RECENT';
const LEAST_RECENT = 'CHAT_LIST.SORT_MENU.ORDERS.LEAST_RECENT';
const SECTIONS = [
  'LAST_ACTIVITY',
  'LAST_MESSAGE',
  'DATE_CREATED',
  'PRIORITY',
  'UNREAD_COUNT',
  'PENDING_RESPONSE',
].map(group => `CHAT_LIST.SORT_MENU.GROUPS.${group}`);

const mountFilter = ({
  activeSort = SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC,
  sortOptions = Object.values(SORT_BY_TYPE),
} = {}) => {
  const updateUISettings = vi.fn();
  const setChatSortFilter = vi.fn();
  const store = createStore({
    getters: {
      getChatStatusFilter: () => 'open',
      getChatSortFilter: () => activeSort,
      getConversationSortOptions: () => sortOptions,
      getUISettings: () => ({}),
      'accounts/isRTL': () => false,
    },
    actions: { updateUISettings, setChatSortFilter },
  });
  const wrapper = mount(ConversationBasicFilter, {
    global: {
      plugins: [store],
      stubs: { Teleport: true },
    },
  });

  return { wrapper, updateUISettings, setChatSortFilter };
};

const sectionTitles = wrapper =>
  wrapper
    .findAllComponents(DropdownSection)
    .map(section => section.props('title'));

describe('ConversationBasicFilter', () => {
  it('groups the available sorts and marks the active direction', async () => {
    const { wrapper } = mountFilter({
      activeSort: SORT_BY_TYPE.LAST_MESSAGE_AT_DESC,
    });

    await wrapper.get(SORT_BUTTON).trigger('click');

    expect(sectionTitles(wrapper)).toEqual(SECTIONS);
    expect(wrapper.get('[aria-pressed="true"]').attributes('aria-label')).toBe(
      `${LAST_MESSAGE} · ${MOST_RECENT}`
    );
    wrapper.unmount();
  });

  it('hides the Last message section when its sorts are unavailable', async () => {
    const sortOptions = Object.values(SORT_BY_TYPE).filter(
      sort =>
        ![
          SORT_BY_TYPE.LAST_MESSAGE_AT_ASC,
          SORT_BY_TYPE.LAST_MESSAGE_AT_DESC,
        ].includes(sort)
    );
    const { wrapper } = mountFilter({ sortOptions });

    await wrapper.get(SORT_BUTTON).trigger('click');

    expect(sectionTitles(wrapper)).toEqual(
      SECTIONS.filter(title => title !== LAST_MESSAGE)
    );
    wrapper.unmount();
  });

  it('applies and saves a sort selected from a section', async () => {
    const { wrapper, updateUISettings, setChatSortFilter } = mountFilter();
    const value = SORT_BY_TYPE.LAST_MESSAGE_AT_ASC;

    await wrapper.get(SORT_BUTTON).trigger('click');
    await wrapper
      .get(`[aria-label="${LAST_MESSAGE} · ${LEAST_RECENT}"]`)
      .trigger('click');

    expect(wrapper.emitted('changeFilter')).toEqual([[value, 'sort']]);
    expect(setChatSortFilter).toHaveBeenCalledWith(expect.any(Object), value);
    expect(updateUISettings).toHaveBeenCalledWith(expect.any(Object), {
      uiSettings: {
        conversations_filter_by: { status: 'open', order_by: value },
      },
    });
    expect(wrapper.get(SORT_BUTTON).attributes('aria-expanded')).toBe('false');
    wrapper.unmount();
  });
});
