import { flushPromises, shallowMount } from '@vue/test-utils';
import { computed, ref } from 'vue';
import { createStore } from 'vuex';
import SearchView from '../SearchView.vue';
import conversationSearch, {
  initialState,
} from 'dashboard/store/modules/conversationSearch';

const mocks = vi.hoisted(() => ({
  store: null,
  account: null,
  route: null,
  api: {
    contacts: vi.fn(),
    conversations: vi.fn(),
    messages: vi.fn(),
    articles: vi.fn(),
  },
}));

vi.mock('dashboard/api/search', () => ({ default: mocks.api }));
vi.mock('dashboard/composables/store.js', () => ({
  useStore: () => mocks.store,
  useMapGetter: name => computed(() => mocks.store.getters[name]),
}));
vi.mock('vue-router', () => ({
  useRoute: () => mocks.route,
  useRouter: () => ({ replace: vi.fn() }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount: mocks.account }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    shouldShow: () => true,
    isFeatureFlagEnabled: () => true,
  }),
}));
vi.mock('dashboard/components/policy.vue', () => ({
  default: { template: '<div><slot /></div>' },
}));
vi.mock('dashboard/components-next/button/Button.vue', () => ({
  default: { template: '<button />' },
}));
vi.mock('../SearchHeader.vue', () => ({ default: { template: '<div />' } }));
vi.mock('../SearchTabs.vue', () => ({ default: { template: '<div />' } }));
vi.mock('../SearchResultConversationsList.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../SearchResultMessagesList.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../SearchResultContactsList.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../SearchResultArticlesList.vue', () => ({
  default: { template: '<div />' },
}));

const response = (ids, meta) => ({
  data: {
    payload: { conversations: ids.map(id => ({ id })) },
    ...(meta && { meta }),
  },
});

const mountView = () =>
  shallowMount(SearchView, {
    global: { stubs: { Policy: false, 'fluent-icon': true } },
  });

const records = () =>
  mocks.store.getters['conversationSearch/getConversationRecords'];

let wrapper;

afterEach(() => wrapper?.unmount());

beforeEach(() => {
  mocks.route = {
    params: { accountId: '1', tab: 'conversations' },
    query: { q: 'renewal' },
  };
  mocks.account = ref({ id: 1 });
  mocks.store = createStore({
    modules: {
      conversationSearch: {
        ...conversationSearch,
        state: () => structuredClone(initialState),
      },
      agents: { namespaced: true, actions: { get: vi.fn() } },
    },
  });
  mocks.api.contacts.mockResolvedValue({ data: { payload: { contacts: [] } } });
  mocks.api.messages.mockResolvedValue({ data: { payload: { messages: [] } } });
  mocks.api.articles.mockResolvedValue({ data: { payload: { articles: [] } } });
  mocks.api.conversations.mockResolvedValue(response([1]));
});

describe('conversation search navigation', () => {
  it('keeps a URL-restored search alive when the account is already loaded', async () => {
    wrapper = mountView();
    await flushPromises();

    expect(mocks.api.conversations).toHaveBeenCalledTimes(1);
    expect(mocks.api.conversations.mock.calls[0][0].signal.aborted).toBe(false);
    expect(records()).toEqual([{ id: 1 }]);
  });

  it('restores the URL search when the account loads after mounting', async () => {
    mocks.account.value = null;
    wrapper = mountView();
    expect(mocks.api.conversations).not.toHaveBeenCalled();

    mocks.account.value = { id: 1 };
    await flushPromises();

    expect(mocks.api.conversations).toHaveBeenCalledTimes(1);
    expect(records()).toEqual([{ id: 1 }]);
  });

  it('clears earlier results when mounting without a query', async () => {
    mocks.route.query = {};
    mocks.store.state.conversationSearch.conversationRecords = [{ id: 99 }];
    wrapper = mountView();
    await flushPromises();

    expect(records()).toEqual([]);
    expect(mocks.api.conversations).not.toHaveBeenCalled();
  });

  it('retries the failed legacy page and appends it to the current results', async () => {
    mocks.api.conversations.mockResolvedValueOnce(
      response(Array.from({ length: 15 }, (_, index) => index + 1))
    );
    wrapper = mountView();
    await flushPromises();
    mocks.api.conversations.mockRejectedValueOnce(new Error('unavailable'));

    await wrapper.find('[label="SEARCH.LOAD_MORE"]').trigger('click');
    await flushPromises();
    expect(records()).toHaveLength(15);
    mocks.api.conversations.mockResolvedValueOnce(response([16]));

    await wrapper.find('[label="SEARCH.RETRY"]').trigger('click');
    await flushPromises();

    expect(
      mocks.api.conversations.mock.calls.map(([payload]) => payload.page)
    ).toEqual([1, 2, 2]);
    expect(records().map(record => record.id)).toEqual(
      Array.from({ length: 16 }, (_, index) => index + 1)
    );
  });

  it('preserves ranked cursors through failure, retry and Previous', async () => {
    mocks.api.conversations.mockResolvedValueOnce(
      response([1], { has_more: true, next_cursor: '40' })
    );
    wrapper = mountView();
    await flushPromises();
    mocks.api.conversations.mockResolvedValueOnce(
      response([], { error: true })
    );

    await wrapper.find('[label="SEARCH.NEXT_PAGE"]').trigger('click');
    await flushPromises();
    expect(records()).toEqual([{ id: 1 }]);
    mocks.api.conversations.mockResolvedValueOnce(
      response([2], { has_more: false, next_cursor: null })
    );

    await wrapper.find('[label="SEARCH.RETRY"]').trigger('click');
    await flushPromises();
    expect(records()).toEqual([{ id: 2 }]);
    mocks.api.conversations.mockResolvedValueOnce(
      response([1], { has_more: true, next_cursor: '40' })
    );

    await wrapper.find('[label="SEARCH.PREVIOUS_PAGE"]').trigger('click');
    await flushPromises();
    expect(records()).toEqual([{ id: 1 }]);
    expect(
      mocks.api.conversations.mock.calls.map(([{ page, cursor }]) => ({
        page,
        cursor,
      }))
    ).toEqual([
      { page: 1, cursor: undefined },
      { page: 2, cursor: '40' },
      { page: 2, cursor: '40' },
      { page: 1, cursor: null },
    ]);
  });

  it.each(['date filters', 'account'])(
    'resets ranked navigation when the %s changes',
    async change => {
      mocks.api.conversations.mockResolvedValueOnce(
        response([1], { has_more: true, next_cursor: '40' })
      );
      wrapper = mountView();
      await flushPromises();
      mocks.api.conversations.mockResolvedValueOnce(
        response([2], { has_more: false, next_cursor: null })
      );
      await wrapper.find('[label="SEARCH.NEXT_PAGE"]').trigger('click');
      await flushPromises();
      mocks.api.conversations.mockResolvedValueOnce(
        response([3], { has_more: false, next_cursor: null })
      );

      if (change === 'date filters') {
        const header = wrapper.findComponent({ name: 'SearchHeader' });
        header.vm.$emit('update:filters', {
          from: null,
          in: null,
          dateRange: { from: 1700000000, to: 1732000000 },
        });
        header.vm.$emit('filterChange');
      } else {
        mocks.route.params.accountId = '2';
        mocks.account.value = { id: 2 };
      }
      await flushPromises();

      expect(mocks.api.conversations.mock.lastCall[0]).toEqual(
        expect.objectContaining({ page: 1 })
      );
      expect(mocks.api.conversations.mock.lastCall[0].cursor).toBeUndefined();
      expect(records()).toEqual([{ id: 3 }]);
      expect(wrapper.find('[label="SEARCH.PREVIOUS_PAGE"]').exists()).toBe(
        false
      );
    }
  );

  it('discards an in-flight page when the query changes and resets its cursor history', async () => {
    mocks.api.conversations.mockResolvedValueOnce(
      response([1], { has_more: true, next_cursor: '40' })
    );
    wrapper = mountView();
    await flushPromises();
    let finishOldRequest;
    mocks.api.conversations.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          finishOldRequest = resolve;
        })
    );
    await wrapper.find('[label="SEARCH.NEXT_PAGE"]').trigger('click');
    mocks.api.conversations.mockResolvedValueOnce(
      response([3], { has_more: true, next_cursor: '70' })
    );
    wrapper
      .findComponent({ name: 'SearchHeader' })
      .vm.$emit('search', 'updated');
    await flushPromises();
    finishOldRequest(response([2], { has_more: true, next_cursor: '50' }));
    await flushPromises();

    expect(records()).toEqual([{ id: 3 }]);
    expect(mocks.api.conversations.mock.calls[1][0].signal.aborted).toBe(true);
    mocks.api.conversations.mockResolvedValueOnce(
      response([4], { has_more: false, next_cursor: null })
    );
    await wrapper.find('[label="SEARCH.NEXT_PAGE"]').trigger('click');
    await flushPromises();
    expect(mocks.api.conversations.mock.lastCall[0]).toEqual(
      expect.objectContaining({ q: 'updated', page: 2, cursor: '70' })
    );
  });
});
