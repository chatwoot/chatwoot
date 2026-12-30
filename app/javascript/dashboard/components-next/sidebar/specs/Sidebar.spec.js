import { mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import settingsLocale from 'dashboard/i18n/locale/en/settings.json';
import Sidebar from '../Sidebar.vue';

const mockWindowWidth = ref(640);
const mockSidebarWidth = ref(200);
const mockIsCollapsed = ref(false);
const mockComposeOpen = ref(false);

vi.mock('@vueuse/core', async importOriginal => {
  const actual = await importOriginal();
  return {
    ...actual,
    useWindowSize: () => ({ width: mockWindowWidth }),
    useEventListener: vi.fn(),
  };
});

vi.mock('@vueuse/components', () => ({
  vOnClickOutside: {},
}));

vi.mock('../provider', () => ({
  provideSidebarContext: vi.fn(),
  useSidebarResize: () => ({
    sidebarWidth: mockSidebarWidth,
    isCollapsed: mockIsCollapsed,
    setSidebarWidth: vi.fn(),
    saveWidth: vi.fn(),
    snapToCollapsed: vi.fn(),
    snapToExpanded: vi.fn(),
    COLLAPSED_THRESHOLD: 160,
  }),
}));

vi.mock('../useSidebarKeyboardShortcuts', () => ({
  useSidebarKeyboardShortcuts: vi.fn(),
}));

vi.mock('../SidebarGroup.vue', () => ({
  default: {
    inheritAttrs: false,
    template: '<li class="sidebar-group-stub" />',
  },
}));
vi.mock('../SidebarProfileMenu.vue', () => ({
  default: {
    inheritAttrs: false,
    template: '<div class="sidebar-profile-stub" />',
  },
}));
vi.mock('../SidebarAccountSwitcher.vue', () => ({
  default: {
    inheritAttrs: false,
    template: '<div class="sidebar-account-stub" />',
  },
}));
vi.mock('../SidebarChangelogCard.vue', () => ({
  default: { inheritAttrs: false, template: '<div />' },
}));
vi.mock('../SidebarChangelogButton.vue', () => ({
  default: { inheritAttrs: false, template: '<div />' },
}));
vi.mock('next/icon/Logo.vue', () => ({
  default: { inheritAttrs: false, template: '<span />' },
}));
vi.mock(
  'dashboard/components-next/NewConversation/ComposeConversation.vue',
  () => ({
    default: {
      inheritAttrs: false,
      setup(_, { slots }) {
        return () => slots.trigger?.({ isOpen: mockComposeOpen.value });
      },
    },
  })
);

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    currentAccount: ref({ name: 'Acme' }),
    accountScopedRoute: name => ({ name }),
    isOnChatwootCloud: ref(false),
  }),
}));

vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({ isEnterprise: false }),
}));

vi.mock('dashboard/composables/utils/useKbd', () => ({
  useKbd: () => ref('CTRL K'),
}));

vi.mock('@chatwoot/jumpbar', () => ({
  useCommandBar: () => ({ open: vi.fn() }),
}));

vi.mock('vuex', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
}));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn() }),
  useMapGetter: getter => {
    if (getter === 'accounts/isFeatureEnabledonAccount') {
      return ref(() => false);
    }
    if (
      getter === 'conversationUnreadCounts/getInboxUnreadCount' ||
      getter === 'conversationUnreadCounts/getLabelUnreadCount' ||
      getter === 'conversationUnreadCounts/getTeamUnreadCount' ||
      getter === 'conversationUnreadCounts/getFolderUnreadCount'
    ) {
      return ref(() => 0);
    }
    if (getter === 'sidebarSortPreferences/getSectionSort') {
      return ref(() => undefined);
    }
    if (
      getter === 'inboxes/getInboxes' ||
      getter === 'labels/getLabelsOnSidebar' ||
      getter === 'teams/getMyTeams' ||
      getter === 'customViews/getContactCustomViews' ||
      getter === 'customViews/getConversationCustomViews'
    ) {
      return ref([]);
    }
    if (getter === 'getCurrentAccountId' || getter === 'getCurrentUserID') {
      return ref(1);
    }
    return ref(false);
  },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: key => {
      if (key === 'COMBOBOX.SEARCH_PLACEHOLDER') return 'Search...';
      if (key === 'COMMAND_BAR.SEARCH_PLACEHOLDER') {
        return 'Type a command or search';
      }
      const [section, field] = key.split('.');
      return settingsLocale[section]?.[field] || key;
    },
  }),
}));

const RouterLinkStub = {
  name: 'RouterLink',
  props: ['to'],
  template: '<a href="#"><slot /></a>',
};

describe('Sidebar accessibility', () => {
  let wrapper;

  const mountSidebar = (props = {}) => {
    wrapper = mount(Sidebar, {
      props: {
        isMobileSidebarOpen: false,
        ...props,
      },
      global: {
        components: {
          RouterLink: RouterLinkStub,
        },
      },
      attachTo: document.body,
    });
    return wrapper;
  };

  beforeEach(() => {
    mockWindowWidth.value = 640;
    mockSidebarWidth.value = 200;
    mockIsCollapsed.value = false;
    mockComposeOpen.value = false;
  });

  afterEach(() => {
    wrapper?.unmount();
    document.body.innerHTML = '';
  });

  it('marks the collapsed off-screen mobile sidebar inert and aria-hidden', () => {
    mountSidebar({ isMobileSidebarOpen: false });

    const aside = wrapper.find('aside');
    expect(aside.attributes('id')).toBe('dashboard-sidebar');
    expect(aside.attributes('inert')).toBeDefined();
    expect(aside.attributes('aria-hidden')).toBe('true');
  });

  it('removes inert and aria-hidden when the mobile sidebar is opened', async () => {
    mountSidebar({ isMobileSidebarOpen: false });

    await wrapper.setProps({ isMobileSidebarOpen: true });

    const aside = wrapper.find('aside');
    expect(aside.attributes('inert')).toBeUndefined();
    expect(aside.attributes('aria-hidden')).toBeUndefined();
  });

  it('keeps the desktop sidebar interactive and toggles inert when resized narrow', async () => {
    mockWindowWidth.value = 1280;
    mountSidebar({ isMobileSidebarOpen: false });

    const aside = wrapper.find('aside');
    expect(aside.attributes('inert')).toBeUndefined();
    expect(aside.attributes('aria-hidden')).toBeUndefined();

    mockWindowWidth.value = 640;
    await nextTick();

    expect(aside.attributes('inert')).toBeDefined();
    expect(aside.attributes('aria-hidden')).toBe('true');
  });

  it('blurs retained focus inside the sidebar when it closes on mobile', async () => {
    mountSidebar({ isMobileSidebarOpen: true });

    const searchLink = wrapper.find('a');
    searchLink.element.focus();
    expect(document.activeElement).toBe(searchLink.element);

    await wrapper.setProps({ isMobileSidebarOpen: false });
    await nextTick();

    expect(document.activeElement).not.toBe(searchLink.element);
  });

  it('gives the compose conversation button an accessible name and expanded state', async () => {
    mockWindowWidth.value = 1280;
    mountSidebar({ isMobileSidebarOpen: false });

    const composeButton = wrapper.find('button[aria-label="New conversation"]');
    expect(composeButton.exists()).toBe(true);
    expect(composeButton.attributes('type')).toBe('button');
    expect(composeButton.attributes('title')).toBe('New conversation');
    expect(composeButton.attributes('aria-expanded')).toBe('false');

    mockComposeOpen.value = true;
    await nextTick();

    expect(composeButton.attributes('aria-expanded')).toBe('true');
  });

  it('keeps accessible names on search and compose controls when desktop sidebar is collapsed', () => {
    mockWindowWidth.value = 1280;
    mockIsCollapsed.value = true;
    mountSidebar({ isMobileSidebarOpen: false });

    const searchLink = wrapper.find('a[aria-label="Search..."]');
    const composeButton = wrapper.find('button[aria-label="New conversation"]');
    expect(searchLink.exists()).toBe(true);
    expect(composeButton.exists()).toBe(true);
  });
});
