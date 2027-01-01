import axios from 'axios';
import { mount } from '@vue/test-utils';
import { useConversationLabels } from 'dashboard/composables/useConversationLabels';
import { createStore } from 'vuex';
import ConversationAPI from '../../../../api/conversations';
import LabelsAPI from '../../../../api/labels';
import contactConversations from '../../contactConversations';
import contactLabels from '../../contactLabels';
import conversationLabels from '../../conversationLabels';
import conversations from '../../conversations';
import labels from '../../labels';

vi.mock('axios');
global.axios = axios;

const billing = { id: 1, title: 'billing' };
const vip = { id: 2, title: 'vip' };
const invoices = { id: 1, title: 'invoices' };

describe('label renames', () => {
  let store;

  beforeEach(() => {
    store = createStore({
      modules: {
        contactConversations: {
          ...contactConversations,
          state: {
            records: { 20: [{ id: 9, labels: ['billing'] }, { id: 8 }] },
          },
        },
        contactLabels: { ...contactLabels, state: { records: {} } },
        conversationLabels: {
          ...conversationLabels,
          state: { records: {}, uiFlags: {} },
        },
        conversations: {
          ...conversations,
          state: {
            allConversations: [{ id: 10, labels: ['vip', 'billing'] }],
            selectedChatId: 10,
          },
        },
        labels: { ...labels, state: { records: [billing, vip], uiFlags: {} } },
      },
    });
    store.dispatch('conversationLabels/setConversationLabel', {
      id: 10,
      data: ['vip', 'billing'],
    });
    store.dispatch('contactLabels/setContactLabel', {
      id: 20,
      data: ['billing'],
    });
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  const expectLoadedLabels = ({ conversation, contact }) => {
    expect(
      store.getters['conversationLabels/getConversationLabels'](10)
    ).toEqual(conversation);
    expect(store.state.conversations.allConversations[0].labels).toEqual(
      conversation
    );
    expect(store.getters['contactLabels/getContactLabels'](20)).toEqual(
      contact
    );
  };

  const revalidateWith = async payload => {
    vi.spyOn(LabelsAPI, 'validateCacheKey').mockResolvedValue(false);
    vi.spyOn(LabelsAPI, 'refetchAndCommit').mockResolvedValue({
      data: { payload },
    });
    await store.dispatch('labels/revalidate', { newKey: '2' });
  };

  it('renames loaded labels when another tab or agent renames the label', async () => {
    await revalidateWith([invoices, vip]);

    expectLoadedLabels({
      conversation: ['vip', 'invoices'],
      contact: ['invoices'],
    });
  });

  it('renames labels in the previous conversations of a contact', async () => {
    await revalidateWith([invoices, vip]);

    expect(
      store.getters['contactConversations/getContactConversation'](20)
    ).toEqual([{ id: 9, labels: ['invoices'] }, { id: 8 }]);
  });

  it('renames loaded labels when this tab renames the label', async () => {
    axios.patch.mockResolvedValue({ data: invoices });

    await store.dispatch('labels/update', invoices);

    expectLoadedLabels({
      conversation: ['vip', 'invoices'],
      contact: ['invoices'],
    });
  });

  it('renames loaded labels when a page fetches the labels again', async () => {
    vi.spyOn(LabelsAPI, 'get').mockResolvedValue({
      data: { payload: [invoices, vip] },
    });

    await store.dispatch('labels/get');

    expectLoadedLabels({
      conversation: ['vip', 'invoices'],
      contact: ['invoices'],
    });
  });

  it('keeps the renamed label when an agent then adds another label', async () => {
    const updateLabels = vi
      .spyOn(ConversationAPI, 'updateLabels')
      .mockResolvedValue({ data: { payload: [] } });
    const { vm } = mount(
      { setup: () => useConversationLabels(), template: '<div />' },
      { global: { plugins: [store] } }
    );
    await revalidateWith([invoices, vip]);

    vm.addLabelToConversation({ title: 'urgent' });
    await Promise.resolve();
    await Promise.resolve();

    expect(updateLabels).toHaveBeenCalledWith(10, [
      'vip',
      'invoices',
      'urgent',
    ]);
  });

  it('keeps the new title when a label edit sent before the rename fails', async () => {
    let failUpdate;
    vi.spyOn(ConversationAPI, 'updateLabels').mockReturnValue(
      new Promise((_, reject) => {
        failUpdate = reject;
      })
    );
    const update = store.dispatch('conversationLabels/update', {
      conversationId: 10,
      labels: ['vip', 'billing', 'urgent'],
    });
    await revalidateWith([invoices, vip]);

    failUpdate(new Error('Network error'));
    await update;

    expectLoadedLabels({
      conversation: ['vip', 'invoices'],
      contact: ['invoices'],
    });
  });

  it('handles two labels that swap their titles', async () => {
    await revalidateWith([
      { id: 1, title: 'vip' },
      { id: 2, title: 'billing' },
    ]);

    expectLoadedLabels({ conversation: ['billing', 'vip'], contact: ['vip'] });
  });

  it('leaves loaded labels unchanged when no title changes', async () => {
    const before = store.state.conversations.allConversations[0];

    await revalidateWith([{ ...billing, color: '#000000' }, vip]);

    expectLoadedLabels({
      conversation: ['vip', 'billing'],
      contact: ['billing'],
    });
    expect(store.state.conversations.allConversations[0]).toBe(before);
  });
});
