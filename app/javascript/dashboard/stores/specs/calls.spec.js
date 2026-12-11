import { setActivePinia, createPinia } from 'pinia';
import { cleanupWhatsappSession } from 'dashboard/composables/useWhatsappCallSession';
import { useCallsStore } from '../calls';

vi.mock('dashboard/composables/useWhatsappCallSession', () => ({
  cleanupWhatsappSession: vi.fn(),
}));

describe('calls store', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
  });

  it('applies a status that arrived before the call was added', () => {
    const store = useCallsStore();

    store.handleCallStatusChanged({ callSid: 'CA1', status: 'in-progress' });
    store.addCall({ callSid: 'CA1', conversationId: 12 });

    expect(store.calls[0].status).toBe('in-progress');
    expect(store.pendingStatuses).toEqual({});
  });

  it('forgets an early status once the call ends', () => {
    const store = useCallsStore();

    store.handleCallStatusChanged({ callSid: 'CA1', status: 'in-progress' });
    store.handleCallStatusChanged({ callSid: 'CA1', status: 'completed' });
    store.addCall({ callSid: 'CA1', conversationId: 12 });

    expect(store.calls[0].status).toBeUndefined();
  });

  it('ignores a late ringing update on a connected call', () => {
    const store = useCallsStore();
    store.addCall({ callSid: 'CA1', conversationId: 12 });

    store.handleCallStatusChanged({ callSid: 'CA1', status: 'in-progress' });
    store.handleCallStatusChanged({ callSid: 'CA1', status: 'ringing' });

    expect(store.calls[0].status).toBe('in-progress');
  });

  it('ends the WhatsApp session of the call this tab is on once it ends', () => {
    const store = useCallsStore();
    store.addCall({
      callSid: 'wacid1',
      conversationId: 12,
      provider: 'whatsapp',
    });
    store.setCallActive('wacid1');

    store.handleCallStatusChanged({ callSid: 'wacid1', status: 'completed' });

    expect(cleanupWhatsappSession).toHaveBeenCalledTimes(1);
    expect(store.calls).toEqual([]);
  });

  it('leaves the WhatsApp session alone when another agent call ends', () => {
    const store = useCallsStore();
    store.addCall({
      callSid: 'wacid2',
      conversationId: 12,
      provider: 'whatsapp',
    });

    store.handleCallStatusChanged({ callSid: 'wacid2', status: 'completed' });

    expect(cleanupWhatsappSession).not.toHaveBeenCalled();
    expect(store.calls).toEqual([]);
  });
});
