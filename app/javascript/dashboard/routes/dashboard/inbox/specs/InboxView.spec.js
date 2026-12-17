import { ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import { onBeforeRouteLeave } from 'vue-router';
import InboxView from '../InboxView.vue';

const dispatch = vi.fn();

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: {} }),
  useRouter: () => ({ push: vi.fn() }),
  onBeforeRouteLeave: vi.fn(),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: getter =>
    ({
      'notifications/getFilteredNotifications': ref(() => []),
      getSelectedChat: ref({ id: 2 }),
      getConversationById: ref(() => null),
      'notifications/getUIFlags': ref({ isFetching: false }),
      'notifications/getMeta': ref({ count: 0 }),
    })[getter],
}));
vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}) }),
}));
vi.mock('dashboard/composables/useContactConversationNavigation', () => ({
  CONTACT_CONVERSATION_NAVIGATION: Symbol('navigation'),
  useContactConversationNavigation: () => ({}),
}));
vi.mock(
  'dashboard/components/widgets/conversation/ConversationBox.vue',
  () => ({ default: { template: '<div />' } })
);
vi.mock(
  'dashboard/components/widgets/conversation/ConversationSidebar.vue',
  () => ({ default: { template: '<div />' } })
);

describe('InboxView', () => {
  it('clears the selected conversation when leaving My Inbox', () => {
    shallowMount(InboxView, { global: { mocks: { $t: key => key } } });
    dispatch.mockClear();

    const leaveGuard = onBeforeRouteLeave.mock.calls[0][0];
    leaveGuard();

    expect(dispatch).toHaveBeenCalledWith('clearSelectedState');
  });
});
