import { flushPromises, shallowMount } from '@vue/test-utils';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import { nextTick } from 'vue';
import { createStore } from 'vuex';
import ReplyBox from '../ReplyBox.vue';
import WhatsappTemplates from '../WhatsappTemplates/Modal.vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { appendSignature } from 'dashboard/helper/editorHelper';
import TasksAPI from 'dashboard/api/captain/tasks';

const CHANNELS = [
  { name: 'WhatsApp Cloud', inbox: { channel_type: 'Channel::Whatsapp' } },
  {
    name: 'Twilio WhatsApp',
    inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
  },
  { name: 'API', inbox: { channel_type: 'Channel::Api' } },
  { name: 'Instagram', inbox: { channel_type: 'Channel::Instagram' } },
  { name: 'TikTok', inbox: { channel_type: 'Channel::Tiktok' } },
  { name: 'Facebook', inbox: { channel_type: 'Channel::FacebookPage' } },
  { name: 'Line', inbox: { channel_type: 'Channel::Line' } },
  { name: 'Telegram', inbox: { channel_type: 'Channel::Telegram' } },
  { name: 'Email', inbox: { channel_type: 'Channel::Email' } },
  { name: 'Web widget', inbox: { channel_type: 'Channel::WebWidget' } },
];

const exemptFromMessagingWindow = name =>
  ['WhatsApp Cloud', 'Twilio WhatsApp', 'API'].includes(name);

const REPLIABLE = {
  id: 1,
  inbox_id: 1,
  can_reply: true,
  status: 'open',
  meta: { sender: { id: 2 } },
  messages: [],
};

const buildStore = ({
  inbox,
  chat,
  templates,
  drafts = {},
  inboxes,
  isMetaMessageSendingDisabled = false,
  uiSettings = {},
  signature = '',
  lastEmail = null,
}) =>
  createStore({
    state: {
      chat: { ...REPLIABLE, ...chat },
      replyEditorMode: REPLY_EDITOR_MODES.REPLY,
      drafts: { ...drafts },
    },
    mutations: {
      selectChat: (s, c) => {
        s.chat = c;
      },
      setReplyEditorMode: (s, mode) => {
        s.replyEditorMode = mode;
      },
      setDraft: (s, { key, message }) => {
        s.drafts = { ...s.drafts, [key]: message };
      },
    },
    actions: {
      'draftMessages/setReplyEditorMode': ({ commit }, { mode }) =>
        commit('setReplyEditorMode', mode),
      'draftMessages/set': ({ commit }, payload) => commit('setDraft', payload),
    },
    getters: {
      getSelectedChat: s => s.chat,
      getCurrentUser: () => ({ id: 7, name: 'Agent', accounts: [] }),
      getCurrentAccountId: () => 1,
      getMessageSignature: () => signature,
      getUISettings: () => uiSettings,
      getLastEmailInSelectedChat: () => lastEmail,
      'globalConfig/get': () => ({}),
      'globalConfig/isMetaMessageSendingDisabled': () =>
        isMetaMessageSendingDisabled,
      'inboxes/getInbox': () => inboxId => ({
        id: inboxId,
        ...(inboxes?.[inboxId] || inbox),
      }),
      'inboxes/getWhatsAppTemplates': () => () => templates,
      'contacts/getContact': () => () => ({}),
      'draftMessages/get': s => key => s.drafts[key] || '',
      'draftMessages/getReplyEditorMode': s => s.replyEditorMode,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/getAccount': () => () => ({}),
      'portals/allPortals': () => [],
      'integrations/getUIFlags': () => ({ isFetching: false }),
    },
  });

const mountWith = ({
  inbox,
  chat,
  templates = [{ name: 'greeting' }],
  drafts,
  inboxes,
  isMetaMessageSendingDisabled,
  uiSettings,
  signature,
  lastEmail,
}) => {
  const store = buildStore({
    inbox,
    chat,
    templates,
    drafts,
    inboxes,
    isMetaMessageSendingDisabled,
    uiSettings,
    signature,
    lastEmail,
  });
  const wrapper = shallowMount(ReplyBox, {
    global: {
      plugins: [store],
      mocks: { $t: key => key },
      // The bottom panel sits inside a <Transition>, which shallowMount stubs
      // without rendering its children.
      stubs: { transition: false },
    },
  });
  return { wrapper, store };
};

const topPanel = wrapper =>
  wrapper.findComponent({ name: 'ReplyTopPanel' }).props();
const bottomPanel = wrapper =>
  wrapper.findComponent({ name: 'ReplyBottomPanel' }).props();
const editor = wrapper =>
  wrapper.findComponent({ name: 'WootMessageEditor' }).props();

describe('ReplyBox', () => {
  describe('Instagram incident restriction', () => {
    it('opens in note mode and restores only the private-note draft', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Instagram' },
        isMetaMessageSendingDisabled: true,
        drafts: {
          'draft-1-REPLY': 'unsent public reply',
          'draft-1-NOTE': 'incident note',
        },
      });
      await nextTick();

      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);
      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(editor(wrapper).editorId).toBe('draft-1-NOTE');
      expect(wrapper.vm.message).toBe('incident note');
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'unsent public reply'
      );
    });

    it('preserves draft ownership when switching to a restricted conversation', async () => {
      const drafts = {
        'draft-1-REPLY': 'conversation A reply',
        'draft-1-NOTE': 'conversation A note',
        'draft-2-REPLY': 'conversation B reply',
        'draft-2-NOTE': 'conversation B note',
      };
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        inboxes: {
          1: { channel_type: 'Channel::WebWidget' },
          2: { channel_type: 'Channel::Instagram' },
        },
        drafts,
        isMetaMessageSendingDisabled: true,
      });
      await nextTick();

      store.commit('selectChat', { ...REPLIABLE, id: 2, inbox_id: 2 });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-2-NOTE',
        modelValue: 'conversation B note',
      });
      Object.entries(drafts).forEach(([key, message]) => {
        expect(store.getters['draftMessages/get'](key)).toBe(message);
      });
    });
  });

  describe.each(CHANNELS)('$name', ({ name, inbox }) => {
    it('locks the composer and hides template sends when the conversation has an AI assignee', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
      });

      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
      expect(bottomPanel(wrapper).enableContentTemplates).toBe(false);
      // The note composer stays usable — this is a restriction, not a lockout.
      expect(topPanel(wrapper).isEditorDisabled).toBe(false);
    });

    it('opens directly in note mode when the conversation has an AI assignee', () => {
      const { wrapper, store } = mountWith({
        inbox,
        chat: {
          can_reply: false,
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
      expect(topPanel(wrapper).isEditorDisabled).toBe(false);
    });

    it('opens in reply mode for every other conversation', () => {
      const { wrapper, store } = mountWith({ inbox });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.REPLY
      );
    });

    it.each(['open', 'resolved', 'snoozed'])(
      'keeps the composer available when a %s conversation has an AI assignee',
      status => {
        const { wrapper } = mountWith({
          inbox,
          chat: {
            status,
            meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
          },
        });

        expect(topPanel(wrapper).isReplyRestricted).toBe(false);
        expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(true);
      }
    );

    it('leaves the composer open when a human owns a pending conversation', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'User' },
        },
      });

      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(true);
    });

    it('matches the existing messaging-window rule when no bot is involved', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: { can_reply: false, status: 'resolved' },
      });

      const stillRepliable = exemptFromMessagingWindow(name);
      expect(topPanel(wrapper).isReplyRestricted).toBe(!stillRepliable);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(stillRepliable);
      // WhatsApp/API disable the editor and steer to templates; everywhere
      // else the composer falls back to a usable private note.
      expect(topPanel(wrapper).isEditorDisabled).toBe(stillRepliable);
    });
  });

  it('locks the composer when the conversation has a Captain assistant assignee', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::WebWidget' },
      chat: {
        status: 'pending',
        meta: {
          sender: { id: 2 },
          assignee_type: 'Captain::Assistant',
        },
      },
    });

    expect(topPanel(wrapper).isReplyRestricted).toBe(true);
    expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
  });

  it('hides the template action when the inbox has no templates synced', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
      chat: { can_reply: false, status: 'open' },
      templates: [],
    });

    expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
    expect(topPanel(wrapper).isReplyRestricted).toBe(false);
  });

  describe('drafts', () => {
    const DRAFTS = {
      'draft-1-REPLY': 'half typed reply',
      'draft-1-NOTE': 'a note',
    };

    it('loads the note draft while the conversation has an AI assignee', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
        drafts: DRAFTS,
      });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-1-NOTE',
        modelValue: 'a note',
      });
    });

    it('leaves the saved reply draft intact and restores it on takeover', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
        drafts: DRAFTS,
      });
      await nextTick();
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'half typed reply'
      );

      store.commit('selectChat', {
        ...REPLIABLE,
        status: 'open',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-1-REPLY',
        modelValue: 'half typed reply',
      });
    });
  });

  it('offers content templates on Twilio WhatsApp when the conversation has no AI assignee', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
      chat: { can_reply: true, status: 'open' },
    });

    expect(bottomPanel(wrapper).enableContentTemplates).toBe(true);
  });

  describe('on selecting a conversation', () => {
    const selectChat = async chat => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      store.commit('selectChat', { ...REPLIABLE, id: 99, ...chat });
      await nextTick();
      return { wrapper, store };
    };

    it('switches to note mode when a pending conversation has an AI assignee', async () => {
      const { wrapper } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });

    it('stays in reply mode when a human owns a pending conversation', async () => {
      const { wrapper } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
    });

    it('closes an open template modal when a bot takes over the conversation', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      wrapper
        .findComponent({ name: 'ReplyBottomPanel' })
        .vm.$emit('selectWhatsappTemplate');
      await nextTick();
      expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });
      await nextTick();

      expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(
        false
      );
    });

    it('returns to reply mode once the agent takes over', async () => {
      const { wrapper, store } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        id: 99,
        status: 'open',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });
      await nextTick();

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.REPLY
      );
    });

    it('keeps the agent in note mode after they chose it themselves', async () => {
      const { wrapper } = await selectChat({});
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });

    it('mirrors the forced note mode into the draftMessages store', async () => {
      const { store } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });

      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
    });
  });

  describe('send shortcut', () => {
    const pressEnter = init =>
      document.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', ...init })
      );

    it('ignores Enter while an IME composition is active', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        uiSettings: { editor_message_key: 'enter' },
      });
      await flushPromises();
      wrapper.vm.isFocused = true;
      const onSendReply = vi
        .spyOn(wrapper.vm, 'onSendReply')
        .mockImplementation(() => {});

      pressEnter({ key: 'Process', isComposing: true });
      expect(onSendReply).not.toHaveBeenCalled();

      pressEnter({});
      expect(onSendReply).toHaveBeenCalledTimes(1);

      wrapper.unmount();
    });
  });

  describe('inserting content while a Copilot draft is open', () => {
    it('dismisses the draft and appends the text to the reply', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.message = 'Hello';
      wrapper.vm.copilot.showEditor.value = true;

      emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, 'Thanks for writing');
      await nextTick();

      expect(wrapper.vm.copilot.isActive.value).toBe(false);
      expect(wrapper.vm.message).toBe('Hello\nThanks for writing');
      wrapper.unmount();
    });

    it('keeps the signature after the inserted text', async () => {
      const signature = 'Regards, Agent';
      const { wrapper } = mountWith({
        chat: REPLIABLE,
        inbox: { channel_type: 'Channel::WebWidget' },
        uiSettings: { channel_webwidget_signature_enabled: true },
        signature,
      });
      await flushPromises();
      wrapper.vm.message = appendSignature(
        'Hello',
        signature,
        'Channel::WebWidget'
      );
      wrapper.vm.copilot.showEditor.value = true;

      emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, 'Thanks for writing');
      await nextTick();

      expect(wrapper.vm.message).toBe(
        appendSignature(
          'Hello\nThanks for writing',
          signature,
          'Channel::WebWidget'
        )
      );
      wrapper.unmount();
    });

    it('strips formatting the channel cannot carry', async () => {
      const { wrapper } = mountWith({
        chat: REPLIABLE,
        inbox: { channel_type: 'Channel::Api' },
      });
      await flushPromises();
      wrapper.vm.copilot.showEditor.value = true;

      emitter.emit(
        BUS_EVENTS.INSERT_INTO_RICH_EDITOR,
        'See [the docs](https://example.com) for `details`'
      );
      await nextTick();

      expect(wrapper.vm.message).toBe(
        'See the docs: https://example.com for details'
      );
      wrapper.unmount();
    });

    it('leaves the reply alone when the editor is showing', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.message = 'Hello';

      emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, 'Thanks for writing');
      await nextTick();

      expect(wrapper.vm.message).toBe('Hello');
      wrapper.unmount();
    });
  });

  describe('email quote flag', () => {
    const EMAIL_INBOX = {
      channel_type: 'Channel::Email',
      email: 'support@acme.inc',
    };
    const LAST_EMAIL = {
      id: 5,
      message_type: 0,
      content: 'Where is my order?',
      created_at: 1700000000,
      content_attributes: { email: { from: ['priya@example.com'] } },
    };
    const mountEmail = () =>
      mountWith({ inbox: EMAIL_INBOX, chat: REPLIABLE, lastEmail: LAST_EMAIL });

    it('flags a reply that ends with the appended thread', () => {
      const { wrapper } = mountEmail();

      const payload = wrapper.vm.getMessagePayload('It ships today.');

      expect(payload.message).toContain('> Where is my order?');
      expect(payload.contentAttributes).toEqual({ email_quote_appended: true });
      wrapper.unmount();
    });

    it('marks the reply as unquoted when the agent removed the thread', () => {
      const { wrapper } = mountEmail();
      wrapper.vm.isQuoteRemoved = true;

      const payload = wrapper.vm.getMessagePayload('It ships today.');

      expect(payload.message).toBe('It ships today.');
      expect(payload.contentAttributes).toEqual({
        email_quote_appended: false,
      });
      wrapper.unmount();
    });

    it('sends no flag on a private note', async () => {
      const { wrapper } = mountEmail();
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      const payload = wrapper.vm.getMessagePayload('Internal note');

      expect(payload.contentAttributes).toBeUndefined();
      wrapper.unmount();
    });
  });

  describe('draft written when the conversation opens', () => {
    const DRAFT = {
      content: 'Here is how to reset it.',
      agentNote: '',
      followUpContext: null,
      customerMessageId: 5,
    };
    beforeEach(() => {
      vi.spyOn(TasksAPI, 'dismissReplyDraft').mockResolvedValue({});
    });

    const pressTab = () =>
      document.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Tab', code: 'Tab' })
      );

    it('shows the draft as the placeholder and puts it in the reply on Tab', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.replyDraft.draft.value = { ...DRAFT };
      wrapper.vm.isFocused = true;
      await nextTick();
      expect(wrapper.vm.messagePlaceHolder).toBe(DRAFT.content);

      pressTab();
      await nextTick();

      expect(wrapper.vm.message).toBe(DRAFT.content);
      expect(wrapper.vm.replyDraft.draft.value).toBeNull();
      wrapper.unmount();
    });

    it('never replaces what the agent typed', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.message = 'My own reply';
      wrapper.vm.replyDraft.draft.value = { ...DRAFT };
      wrapper.vm.isFocused = true;
      await nextTick();

      pressTab();
      await nextTick();

      expect(wrapper.vm.message).toBe('My own reply');
      expect(wrapper.vm.replyDraft.draft.value).toEqual(DRAFT);
      wrapper.unmount();
    });

    it('adds a draft accepted from the review panel after the typed text', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.message = 'My own reply';
      wrapper.vm.replyDraft.draft.value = { ...DRAFT };
      await nextTick();

      wrapper.vm.viewReplyDraft();
      expect(wrapper.vm.replyDraft.draft.value).toEqual(DRAFT);
      wrapper.vm.onSubmitCopilotReply();

      expect(wrapper.vm.replyDraft.draft.value).toBeNull();
      expect(TasksAPI.dismissReplyDraft).toHaveBeenCalledWith(1, 5);
      expect(wrapper.vm.message).toBe(`My own reply\n${DRAFT.content}`);
      wrapper.unmount();
    });

    it('hides the draft on a private note', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.replyDraft.draft.value = { ...DRAFT };
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      expect(wrapper.vm.visibleReplyDraft).toBeNull();
      expect(wrapper.vm.messagePlaceHolder).not.toBe(DRAFT.content);
      wrapper.unmount();
    });
  });

  describe('cancelling a pending Copilot suggestion', () => {
    it('cancels generation when Escape is pressed', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.copilot.isGenerating.value = true;

      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
      await nextTick();

      expect(wrapper.vm.copilot.isGenerating.value).toBe(false);
      expect(wrapper.vm.copilot.isActive.value).toBe(false);
      wrapper.unmount();
    });

    it('keeps a finished Copilot draft when Escape is pressed', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.copilot.showEditor.value = true;
      wrapper.vm.copilot.generatedContent.value = 'Ready draft';

      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
      await nextTick();

      expect(wrapper.vm.copilot.showEditor.value).toBe(true);
      expect(wrapper.vm.copilot.generatedContent.value).toBe('Ready draft');
      wrapper.unmount();
    });

    it('cancels an in-flight follow-up without discarding the finished draft', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.copilot.showEditor.value = true;
      wrapper.vm.copilot.generatedContent.value = 'Ready draft';
      wrapper.vm.copilot.isGenerating.value = true;
      wrapper.vm.copilot.isContentReady.value = false;

      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
      await nextTick();

      expect(wrapper.vm.copilot.isGenerating.value).toBe(false);
      expect(wrapper.vm.copilot.showEditor.value).toBe(true);
      expect(wrapper.vm.copilot.generatedContent.value).toBe('Ready draft');
      expect(wrapper.vm.copilot.isContentReady.value).toBe(true);
      wrapper.unmount();
    });

    it('does not cancel generation when Escape closes the emoji picker or a modal', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.copilot.isGenerating.value = true;
      wrapper.vm.showEmojiPicker = true;

      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
      await nextTick();

      expect(wrapper.vm.showEmojiPicker).toBe(false);
      expect(wrapper.vm.copilot.isGenerating.value).toBe(true);

      const modal = document.createElement('div');
      modal.className = 'modal-mask';
      document.body.appendChild(modal);
      try {
        document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
        await nextTick();
        expect(wrapper.vm.copilot.isGenerating.value).toBe(true);
      } finally {
        modal.remove();
      }
      wrapper.unmount();
    });
  });

  describe('canned response files', () => {
    const pdf = {
      signed_id: 'signed-pdf',
      filename: 'guide.pdf',
      content_type: 'application/pdf',
      byte_size: 1024,
      file_url: '/guide.pdf',
    };
    const imageUrl =
      'http://localhost:3000/rails/active_storage/blobs/redirect/signed-image/dashboard.png';
    const content = `Here is the dashboard\n\n![](${imageUrl})`;

    it('attaches the files of a response picked in the editor', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      await flushPromises();

      wrapper
        .findComponent({ name: 'WootMessageEditor' })
        .vm.$emit('attachCannedFiles', { content, files: [pdf] });

      expect(wrapper.vm.attachedFiles).toEqual([
        expect.objectContaining({
          blobSignedId: 'signed-pdf',
          thumb: '/guide.pdf',
          resource: pdf,
        }),
      ]);
      wrapper.unmount();
    });

    it('attaches the images of the text too where the channel cannot show them', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      await flushPromises();

      emitter.emit(BUS_EVENTS.ATTACH_CANNED_FILES, { content, files: [pdf] });

      expect(wrapper.vm.attachedFiles.map(file => file.blobSignedId)).toEqual([
        'signed-image',
        'signed-pdf',
      ]);
      wrapper.unmount();
    });

    it('has no attachment channel where the conversation cannot take files', async () => {
      const web = mountWith({ inbox: { channel_type: 'Channel::WebWidget' } });
      const tiktok = mountWith({
        inbox: { channel_type: 'Channel::Tiktok' },
        chat: {
          additional_attributes: {
            tiktok_capabilities: { image_send: false },
          },
        },
      });
      await flushPromises();

      expect(web.wrapper.vm.attachmentChannel).toEqual(
        expect.objectContaining({ channelType: 'Channel::WebWidget' })
      );
      expect(tiktok.wrapper.vm.attachmentChannel).toBeNull();
      web.wrapper.unmount();
      tiktok.wrapper.unmount();
    });

    it('sends an attached file by its signed id when direct uploads are off', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      await flushPromises();

      emitter.emit(BUS_EVENTS.ATTACH_CANNED_FILES, { content, files: [pdf] });

      expect(wrapper.vm.getMessagePayload('Hello').files).toEqual([
        'signed-pdf',
      ]);
      wrapper.unmount();
    });
  });

  describe('inline no-reply note', () => {
    it('shows the no-reply reason inside the reply box and dismisses it on close', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();

      wrapper.vm.copilot.noReplyReason.value = 'You already answered.';
      await nextTick();

      const note = wrapper.find('[data-testid="copilot-no-reply-note"]');
      expect(note.exists()).toBe(true);

      await note.find('button').trigger('click');
      await nextTick();

      expect(
        wrapper.find('[data-testid="copilot-no-reply-note"]').exists()
      ).toBe(false);
      wrapper.unmount();
    });
  });
});
