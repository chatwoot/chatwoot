import { shallowMount } from '@vue/test-utils';
import ConversationList from '../ConversationList.vue';

vi.mock('dashboard/composables/chatlist/useChatListKeyboardEvents', () => ({
  useChatListKeyboardEvents: vi.fn(),
}));

vi.mock('../ConversationItem.vue', () => ({
  default: { name: 'ConversationItem', template: '<div />' },
}));

describe('ConversationList', () => {
  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('backs off when load more is requested again without the list growing', () => {
    const wrapper = shallowMount(ConversationList, {
      props: { conversationList: [{ id: 1 }] },
      global: { mocks: { $t: key => key } },
    });
    const observer = wrapper.findComponent({ name: 'IntersectionObserver' });

    observer.vm.$emit('observed');
    observer.vm.$emit('observed');
    expect(wrapper.emitted('loadMore')).toHaveLength(1);

    vi.advanceTimersByTime(1999);
    expect(wrapper.emitted('loadMore')).toHaveLength(1);

    vi.advanceTimersByTime(1);
    expect(wrapper.emitted('loadMore')).toHaveLength(2);
  });
});
