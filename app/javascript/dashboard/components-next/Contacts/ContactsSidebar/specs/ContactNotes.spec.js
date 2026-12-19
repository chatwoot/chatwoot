import { flushPromises, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import contactNotes from 'dashboard/store/modules/contactNotes';
import ContactNotesAPI from 'dashboard/api/contactNotes';
import IntersectionObserver from 'dashboard/components/IntersectionObserver.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ContactNoteItem from '../components/ContactNoteItem.vue';
import ContactNotes from '../ContactNotes.vue';

vi.mock('dashboard/api/contactNotes', () => ({ default: { get: vi.fn() } }));

const buildNotesPage = (page, count) => ({
  data: {
    payload: Array.from({ length: count }, (_, index) => ({
      id: page * 100 + index,
      content: `Note ${page}-${index}`,
      created_at: 10000 - page * 100 - index,
    })),
    meta: { total_count: 21, page, total_pages: 2 },
  },
});

describe('Contact page ContactNotes', () => {
  let store;
  let router;

  beforeEach(async () => {
    ContactNotesAPI.get.mockReset();
    store = createStore({
      getters: { getCurrentUser: () => ({ id: 1 }) },
      modules: {
        contactNotes: {
          ...contactNotes,
          state: () => ({
            records: {},
            meta: {},
            uiFlags: {
              isFetching: false,
              isFetchingMore: false,
              isCreating: false,
              isDeleting: false,
            },
          }),
        },
      },
    });
    router = createRouter({
      history: createMemoryHistory(),
      routes: [
        {
          path: '/app/accounts/:accountId/contacts/:contactId',
          component: { template: '<div />' },
        },
      ],
    });
    await router.push('/app/accounts/1/contacts/7');
    await router.isReady();
  });

  it('stops loading more after a failed page until the agent clicks Load more', async () => {
    ContactNotesAPI.get
      .mockResolvedValueOnce(buildNotesPage(1, 20))
      .mockRejectedValueOnce(new Error('Network Error'))
      .mockResolvedValueOnce(buildNotesPage(2, 1));
    await store.dispatch('contactNotes/get', { contactId: '7' });
    const wrapper = shallowMount(ContactNotes, {
      global: { plugins: [store, router] },
    });
    await flushPromises();

    wrapper.findComponent(IntersectionObserver).vm.$emit('observed');
    await flushPromises();

    expect(ContactNotesAPI.get).toHaveBeenCalledTimes(2);
    expect(wrapper.findComponent(IntersectionObserver).exists()).toBe(false);
    const loadMoreButton = wrapper
      .findAllComponents(Button)
      .find(button => button.props('label') === 'CONTACTS_LAYOUT.LOAD_MORE');

    await loadMoreButton.trigger('click');
    await flushPromises();

    expect(ContactNotesAPI.get).toHaveBeenCalledTimes(3);
    expect(ContactNotesAPI.get).toHaveBeenLastCalledWith('7', 2);
    expect(wrapper.findAllComponents(ContactNoteItem)).toHaveLength(21);
  });

  it('disables delete on every note while a delete is running', async () => {
    ContactNotesAPI.get.mockResolvedValueOnce(buildNotesPage(1, 20));
    await store.dispatch('contactNotes/get', { contactId: '7' });
    const wrapper = shallowMount(ContactNotes, {
      global: { plugins: [store, router] },
    });
    await flushPromises();

    store.commit('contactNotes/SET_CONTACT_NOTES_UI_FLAG', {
      isDeleting: true,
    });
    await flushPromises();

    const noteItems = wrapper.findAllComponents(ContactNoteItem);
    expect(noteItems).toHaveLength(20);
    expect(noteItems.every(item => item.props('isLoading'))).toBe(true);
  });
});
