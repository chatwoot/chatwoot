import { flushPromises, mount } from '@vue/test-utils';
import { nextTick } from 'vue';
import { createStore } from 'vuex';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { CMD_RESOLVE_CONVERSATION } from 'dashboard/helper/commandbar/events';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';
import ReplySendButton from './ReplySendButton.vue';

vi.mock('dashboard/composables/useConversationRequiredAttributes');

const OPEN_CHAT = { id: 1, status: 'open', custom_attributes: { plan: 'pro' } };
const RESOLVE_LABEL = 'CONVERSATION.HEADER.RESOLVE_ACTION';

const checkMissingAttributes = vi.fn();
const openAttributesModal = vi.fn();
const closeAttributesModal = vi.fn();
const toggleStatus = vi.fn();

const mountButton = async ({ chat = OPEN_CHAT, ...props }) => {
  const store = createStore({
    state: { chat },
    mutations: {
      selectChat: (state, selected) => {
        state.chat = selected;
      },
    },
    getters: { getSelectedChat: state => state.chat },
    actions: { toggleStatus },
  });
  const wrapper = mount(ReplySendButton, {
    props: {
      label: 'Send',
      hasDraft: true,
      canSendWithShortcut: true,
      onSend: async () => [Promise.resolve()],
      ...props,
    },
    global: {
      plugins: [store],
      stubs: {
        transition: true,
        ConversationResolveAttributesModal: {
          template: '<div />',
          methods: { open: openAttributesModal, close: closeAttributesModal },
        },
      },
    },
  });
  await flushPromises();
  return { wrapper, store, button: wrapper.find('button') };
};

const pressSendAndResolve = async () => {
  document.dispatchEvent(
    new KeyboardEvent('keydown', {
      key: 'Enter',
      code: 'Enter',
      ctrlKey: true,
      shiftKey: true,
    })
  );
  await flushPromises();
};

const replySent = async (delivery = Promise.resolve()) => {
  emitter.emit(BUS_EVENTS.MESSAGE_SENT, { delivery });
  await flushPromises();
};

describe('ReplySendButton', () => {
  beforeEach(() => {
    checkMissingAttributes.mockReturnValue({ hasMissing: false, missing: [] });
    useConversationRequiredAttributes.mockReturnValue({
      checkMissingAttributes,
    });
  });

  describe('send and resolve', () => {
    it('resolves on Shift + click and only sends on a plain click', async () => {
      const onSend = vi.fn(async () => [Promise.resolve()]);
      const { wrapper, button } = await mountButton({ onSend });

      await button.trigger('click');
      await flushPromises();
      expect(onSend).toHaveBeenCalledTimes(1);
      expect(toggleStatus).not.toHaveBeenCalled();

      await button.trigger('click', { shiftKey: true });
      await flushPromises();
      expect(onSend).toHaveBeenCalledTimes(2);
      expect(toggleStatus).toHaveBeenCalledWith(expect.anything(), {
        conversationId: 1,
        status: 'resolved',
        customAttributes: null,
      });
      wrapper.unmount();
    });

    it('resolves the conversation the reply was sent from, once the server has it', async () => {
      let markDelivered;
      const delivery = new Promise(resolve => {
        markDelivered = resolve;
      });
      const { wrapper, store, button } = await mountButton({
        onSend: async () => [delivery],
      });

      await pressSendAndResolve();
      await replySent();
      store.commit('selectChat', { ...OPEN_CHAT, id: 2 });
      expect(button.text()).not.toContain(RESOLVE_LABEL);
      expect(toggleStatus).not.toHaveBeenCalled();

      markDelivered();
      await flushPromises();

      expect(toggleStatus).toHaveBeenCalledTimes(1);
      expect(toggleStatus).toHaveBeenCalledWith(expect.anything(), {
        conversationId: 1,
        status: 'resolved',
        customAttributes: null,
      });
      wrapper.unmount();
    });

    it('leaves the conversation open when the reply fails to send', async () => {
      const toasts = [];
      const onToast = ({ message }) => toasts.push(message);
      emitter.on('newToastMessage', onToast);
      const { wrapper } = await mountButton({
        onSend: async () => [Promise.reject(new Error('Network Error'))],
      });

      await pressSendAndResolve();

      expect(toggleStatus).not.toHaveBeenCalled();
      expect(toasts).toEqual(['CONVERSATION.REPLYBOX.SEND_AND_RESOLVE_FAILED']);
      emitter.off('newToastMessage', onToast);
      wrapper.unmount();
    });

    it('only sends when the conversation is already resolved', async () => {
      const onSend = vi.fn(async () => [Promise.resolve()]);
      const { wrapper } = await mountButton({
        chat: { ...OPEN_CHAT, status: 'resolved' },
        onSend,
      });

      await pressSendAndResolve();

      expect(onSend).toHaveBeenCalledTimes(1);
      expect(toggleStatus).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('asks for the required attributes before it sends anything', async () => {
      const missing = [{ value: 'close_reason', type: 'text' }];
      checkMissingAttributes.mockReturnValue({ hasMissing: true, missing });
      const onSend = vi.fn(async () => [Promise.resolve()]);
      const { wrapper } = await mountButton({ onSend });

      await pressSendAndResolve();

      expect(openAttributesModal).toHaveBeenCalledWith(missing, {
        plan: 'pro',
      });
      expect(onSend).not.toHaveBeenCalled();

      wrapper
        .findComponent({ ref: 'attributesModalRef' })
        .vm.$emit('submit', { attributes: { close_reason: 'refund' } });
      await flushPromises();

      expect(onSend).toHaveBeenCalledTimes(1);
      expect(toggleStatus).toHaveBeenCalledWith(expect.anything(), {
        conversationId: 1,
        status: 'resolved',
        customAttributes: { plan: 'pro', close_reason: 'refund' },
      });
      wrapper.unmount();
    });

    it('closes the attributes dialog when the conversation changes', async () => {
      const missing = [{ value: 'close_reason', type: 'text' }];
      checkMissingAttributes.mockReturnValue({ hasMissing: true, missing });
      const { wrapper, store } = await mountButton({});

      await pressSendAndResolve();
      store.commit('selectChat', { ...OPEN_CHAT, id: 2 });
      await nextTick();

      expect(closeAttributesModal).toHaveBeenCalledTimes(1);
      wrapper.unmount();
    });

    it('ignores the shortcut while the editor is not ready to send', async () => {
      const onSend = vi.fn(async () => [Promise.resolve()]);
      const { wrapper } = await mountButton({
        canSendWithShortcut: false,
        onSend,
      });

      await pressSendAndResolve();

      expect(onSend).not.toHaveBeenCalled();
      wrapper.unmount();
    });
  });

  describe('resolve offer after a reply', () => {
    const mountAfterReply = async () => {
      const mounted = await mountButton({ hasDraft: false, disabled: true });
      await replySent();
      return mounted;
    };

    it('turns into Resolve in the same spot and resolves on click', async () => {
      const resolveRequested = vi.fn();
      emitter.on(CMD_RESOLVE_CONVERSATION, resolveRequested);
      const { wrapper, button } = await mountAfterReply();

      expect(button.text()).toContain(RESOLVE_LABEL);
      expect(button.attributes('disabled')).toBeUndefined();

      await button.trigger('click');

      expect(resolveRequested).toHaveBeenCalledTimes(1);
      emitter.off(CMD_RESOLVE_CONVERSATION, resolveRequested);
      wrapper.unmount();
    });

    it('resolves with the shortcut while Resolve is showing', async () => {
      const resolveRequested = vi.fn();
      emitter.on(CMD_RESOLVE_CONVERSATION, resolveRequested);
      const { wrapper } = await mountAfterReply();

      await pressSendAndResolve();

      expect(resolveRequested).toHaveBeenCalledTimes(1);
      emitter.off(CMD_RESOLVE_CONVERSATION, resolveRequested);
      wrapper.unmount();
    });

    it('ignores the second click of a double click on Send', async () => {
      const resolveRequested = vi.fn();
      emitter.on(CMD_RESOLVE_CONVERSATION, resolveRequested);
      const { wrapper, button } = await mountAfterReply();

      button.element.dispatchEvent(
        new MouseEvent('click', { bubbles: true, detail: 2 })
      );

      expect(resolveRequested).not.toHaveBeenCalled();
      emitter.off(CMD_RESOLVE_CONVERSATION, resolveRequested);
      wrapper.unmount();
    });

    it('stays on Send when the reply fails to deliver', async () => {
      const { wrapper, button } = await mountButton({
        hasDraft: false,
        disabled: true,
      });

      await replySent(Promise.reject(new Error('Request failed')));

      expect(button.text()).toBe('Send');
      wrapper.unmount();
    });

    it('goes back to Send as soon as there is a new draft', async () => {
      const { wrapper, button } = await mountAfterReply();

      await wrapper.setProps({ hasDraft: true, disabled: false });

      expect(button.text()).toBe('Send');
      wrapper.unmount();
    });

    it('goes back to Send after five seconds', async () => {
      vi.useFakeTimers();
      const { wrapper, button } = await mountAfterReply();

      vi.advanceTimersByTime(5000);
      await nextTick();

      expect(button.text()).toBe('Send');
      vi.useRealTimers();
      wrapper.unmount();
    });
  });
});
