import { mount } from '@vue/test-utils';
import EmailTranscriptModal from '../EmailTranscriptModal.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const chat = assignee => ({ id: 1, meta: { assignee_type: 'User', assignee } });

const mountModal = (assignee, dispatch) =>
  mount(EmailTranscriptModal, {
    props: { show: true, currentChat: chat(assignee) },
    global: { mocks: { $t: key => key, $store: { dispatch } } },
  });

describe('EmailTranscriptModal', () => {
  it('sends the transcript to a selected user with an email', async () => {
    const dispatch = vi.fn();
    const email = 'agent@example.com';
    const wrapper = mountModal({ email }, dispatch);
    const submit = wrapper.get('button[type="submit"]').element;

    expect(submit.disabled).toBe(true);
    await wrapper.get('#assignee').setValue();
    expect(submit.disabled).toBe(false);
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenCalledWith('sendEmailTranscript', {
      email,
      conversationId: 1,
    });
  });

  it.each([{ id: 1 }, null])(
    'disables sending when a realtime update removes the address (%j)',
    async assignee => {
      const dispatch = vi.fn();
      const wrapper = mountModal({ email: 'agent@example.com' }, dispatch);
      await wrapper.get('#assignee').setValue();
      await wrapper.setProps({ currentChat: chat(assignee) });

      expect(wrapper.find('#assignee').exists()).toBe(false);
      expect(wrapper.get('button[type="submit"]').element.disabled).toBe(true);
      await wrapper.get('form').trigger('submit');
      expect(dispatch).not.toHaveBeenCalled();
    }
  );
});
