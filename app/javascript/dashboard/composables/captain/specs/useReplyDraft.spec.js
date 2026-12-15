import { ref, nextTick, defineComponent } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { useReplyDraft } from '../useReplyDraft';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useTrack } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import { CAPTAIN_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import TasksAPI from 'dashboard/api/captain/tasks';

vi.mock('dashboard/composables/store');
vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables');
vi.mock('dashboard/api/captain/tasks');

const incoming = id => ({ id, message_type: MESSAGE_TYPE.INCOMING });
const outgoing = id => ({ id, message_type: MESSAGE_TYPE.OUTGOING });

describe('useReplyDraft', () => {
  let currentChat;
  let replyDraft;

  const openConversation = (messages, overrides = {}) => {
    currentChat.value = { id: 7, status: 'open', messages, ...overrides };
  };

  const mountComposable = () => {
    mount(
      defineComponent({
        setup() {
          replyDraft = useReplyDraft();
          return () => null;
        },
      })
    );
  };

  beforeEach(() => {
    vi.clearAllMocks();
    currentChat = ref({});
    useMapGetter.mockReturnValue(currentChat);
    useAccount.mockReturnValue({ isCloudFeatureEnabled: () => true });
    TasksAPI.dismissReplyDraft.mockResolvedValue({});
    TasksAPI.replyDraft.mockResolvedValue({
      data: { message: 'Stored draft' },
    });
  });

  it('shows the stored draft when the customer wrote last', async () => {
    openConversation([outgoing(1), incoming(2)]);
    mountComposable();
    await flushPromises();

    expect(TasksAPI.replyDraft).toHaveBeenCalledWith(
      7,
      expect.any(AbortSignal)
    );
    expect(replyDraft.draft.value.content).toBe('Stored draft');
  });

  it('waits for the draft when the server starts writing one', async () => {
    TasksAPI.replyDraft.mockResolvedValue({ data: { request_id: 'req-1' } });
    openConversation([incoming(3)]);
    mountComposable();
    await flushPromises();
    expect(replyDraft.draft.value).toBeNull();

    emitter.emit(BUS_EVENTS.CAPTAIN_REPLY_SUGGESTION_READY, {
      conversation_id: 7,
      request_id: 'req-1',
      message: 'Fresh draft',
      note_for_agent: 'Check the plan first.',
    });
    await flushPromises();

    expect(replyDraft.draft.value).toMatchObject({
      content: 'Fresh draft',
      agentNote: 'Check the plan first.',
    });
  });

  it('does not ask for a draft when an agent replied last', async () => {
    openConversation([incoming(4), outgoing(5)]);
    mountComposable();
    await flushPromises();

    expect(TasksAPI.replyDraft).not.toHaveBeenCalled();
  });

  it('does not ask for a draft when the feature is off', async () => {
    useAccount.mockReturnValue({ isCloudFeatureEnabled: () => false });
    openConversation([incoming(6)]);
    mountComposable();
    await flushPromises();

    expect(TasksAPI.replyDraft).not.toHaveBeenCalled();
  });

  it('drops the draft and asks again when the customer writes again', async () => {
    openConversation([incoming(8)]);
    mountComposable();
    await flushPromises();
    expect(replyDraft.draft.value.content).toBe('Stored draft');

    let resolveRequest;
    TasksAPI.replyDraft.mockReturnValue(
      new Promise(resolve => {
        resolveRequest = resolve;
      })
    );
    openConversation([incoming(8), incoming(9)]);
    await nextTick();
    expect(replyDraft.draft.value).toBeNull();

    resolveRequest({ data: { message: 'Newer draft' } });
    await flushPromises();
    expect(replyDraft.draft.value.content).toBe('Newer draft');
  });

  it('does not offer a dismissed draft again for the same customer message', async () => {
    openConversation([incoming(10)]);
    mountComposable();
    await flushPromises();

    replyDraft.dismiss();
    expect(TasksAPI.dismissReplyDraft).toHaveBeenCalledWith(7, 10);
    expect(useTrack).toHaveBeenCalledWith(
      CAPTAIN_EVENTS.REPLY_DRAFT_DISMISSED,
      { conversationId: 7 }
    );

    currentChat.value = { id: 8, status: 'open', messages: [outgoing(11)] };
    await flushPromises();
    openConversation([incoming(10)]);
    await flushPromises();

    expect(TasksAPI.replyDraft).toHaveBeenCalledTimes(1);
    expect(replyDraft.draft.value).toBeNull();
  });

  it('leaves the reply box alone when the request fails', async () => {
    TasksAPI.replyDraft.mockRejectedValue(new Error('Network Error'));
    openConversation([incoming(12)]);
    mountComposable();
    await flushPromises();

    expect(replyDraft.draft.value).toBeNull();
  });
});
