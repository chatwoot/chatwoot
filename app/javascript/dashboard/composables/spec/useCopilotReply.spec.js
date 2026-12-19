import { useCopilotReply } from '../useCopilotReply';
import { useCaptain } from 'dashboard/composables/useCaptain';
import { useCopilotDot } from 'dashboard/composables/useCopilotDot';
import { useTrack } from 'dashboard/composables';

vi.mock('dashboard/composables/useCaptain');
vi.mock('dashboard/composables/useCopilotDot');
vi.mock('dashboard/composables', () => ({
  useTrack: vi.fn(),
}));

describe('useCopilotReply', () => {
  const processEvent = vi.fn();
  const followUp = vi.fn();

  beforeEach(() => {
    vi.clearAllMocks();
    useCaptain.mockReturnValue({
      processEvent,
      followUp,
      currentChat: { value: { id: 42 } },
    });
    useCopilotDot.mockReturnValue({ openCopilot: vi.fn() });
  });

  it('keeps agentNote separate from accepted message and clears it on accept', async () => {
    processEvent.mockResolvedValue({
      message: 'Happy to check on that for you.',
      followUpContext: { event_name: 'reply_suggestion' },
      agentNote: 'Verify the refund status before sending.',
    });

    const copilot = useCopilotReply();
    await copilot.execute('reply_suggestion', '');

    expect(copilot.generatedContent.value).toBe(
      'Happy to check on that for you.'
    );
    expect(copilot.agentNote.value).toBe(
      'Verify the refund status before sending.'
    );

    const accepted = copilot.accept();

    expect(accepted).toBe('Happy to check on that for you.');
    expect(copilot.agentNote.value).toBe('');
    expect(useTrack).toHaveBeenCalled();
  });

  it('clears agentNote on reset', async () => {
    processEvent.mockResolvedValue({
      message: 'Draft reply',
      agentNote: 'Check account tier.',
    });

    const copilot = useCopilotReply();
    await copilot.execute('reply_suggestion', '');
    copilot.reset();

    expect(copilot.agentNote.value).toBe('');
  });

  it('stores noReplyReason for inline display and clears it on dismiss or reset', async () => {
    processEvent.mockResolvedValue({
      message: '',
      noReplyReason: 'You already confirmed the refund.',
    });

    const copilot = useCopilotReply();
    await copilot.execute('reply_suggestion', '');

    expect(copilot.showEditor.value).toBe(false);
    expect(copilot.noReplyReason.value).toBe(
      'You already confirmed the refund.'
    );

    copilot.dismissNoReplyReason();
    expect(copilot.noReplyReason.value).toBeNull();
  });
});
