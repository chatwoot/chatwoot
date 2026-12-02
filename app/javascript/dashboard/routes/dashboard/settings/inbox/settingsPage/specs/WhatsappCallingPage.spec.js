import { mount, flushPromises } from '@vue/test-utils';
import WhatsappCallingPage from '../WhatsappCallingPage.vue';
import CallBusinessHours from '../calls/CallBusinessHours.vue';
import CallSettingsOption from '../calls/CallSettingsOption.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import InboxesAPI from 'dashboard/api/inboxes';

const { dispatch, alert } = vi.hoisted(() => ({
  dispatch: vi.fn(),
  alert: vi.fn(),
}));

vi.mock('vuex', async importOriginal => ({
  ...(await importOriginal()),
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    setInboundCalls: vi.fn(),
    setCallRouting: vi.fn(),
    setCallRecording: vi.fn(),
    setWhatsappCallbackPermission: vi.fn(),
    enableWhatsappCalling: vi.fn(),
    disableWhatsappCalling: vi.fn(),
    getWhatsappCallHours: vi.fn(),
    applyWhatsappCallHours: vi.fn(),
  },
}));

const inbox = {
  id: 52,
  inbound_calls_enabled: true,
  ring_strategy: 'simultaneous',
  ring_step_seconds: 20,
  assignee_rings_first: true,
  business_hours_calls_enabled: false,
  working_hours_enabled: true,
  timezone: 'America/Los_Angeles',
  working_hours: [
    {
      day_of_week: 1,
      closed_all_day: false,
      open_all_day: false,
      open_hour: 9,
      open_minutes: 0,
      close_hour: 17,
      close_minutes: 0,
    },
  ],
  call_cooldown_seconds: 0,
  recording_enabled: true,
  transcription_enabled: true,
  provider_config: { calling_enabled: true, call_permission_request_body: '' },
};

const mountPage = (overrides = {}) =>
  mount(WhatsappCallingPage, {
    props: { inbox: { ...inbox, ...overrides } },
    global: { stubs: { Icon: true, Spinner: true } },
  });

const saveButton = wrapper => wrapper.findAll('button').at(-1);
const callingKey = key => `INBOX_MGMT.CALL_SETTINGS.CALLING.${key}`;
const callingSwitch = wrapper =>
  wrapper.get(`button[role="switch"][aria-label="${callingKey('WHATSAPP')}"]`);
const businessHoursSwitch = wrapper =>
  wrapper.getComponent(CallBusinessHours).get('button[role="switch"]');
const outOfHoursKey = key => `INBOX_MGMT.CALL_SETTINGS.OUT_OF_HOURS.${key}`;

describe('WhatsappCallingPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    Object.values(InboxesAPI).forEach(fn => fn.mockResolvedValue({}));
    dispatch.mockResolvedValue({});
  });

  it('shows no greeting, which WhatsApp calls cannot play', () => {
    const wrapper = mountPage();

    expect(wrapper.find('#call-greeting-52').exists()).toBe(false);
  });

  it('sends a missed-call message only once turned on', async () => {
    const wrapper = mountPage();
    const sendMessage = wrapper
      .findAllComponents(CallSettingsOption)
      .find(
        option =>
          option.props('label') ===
          'INBOX_MGMT.CALL_SETTINGS.UNANSWERED.WHATSAPP_SEND'
      );

    expect(wrapper.find('#call-missed-message-52').exists()).toBe(false);

    await sendMessage.find('input').setValue(true);
    await wrapper
      .find('#call-missed-message-52')
      .setValue(' We missed you, reply here. ');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      channel: {
        provider_config: {
          ...inbox.provider_config,
          call_permission_request_body: null,
          missed_call_message_enabled: true,
          missed_call_message: 'We missed you, reply here.',
          call_recording_purpose: null,
          call_recording_announcement_language: 'en',
          recording_enabled: true,
          transcription_enabled: true,
        },
      },
    });
  });

  it('saves asking callers for permission to call back after the other settings, so they cannot undo it', async () => {
    const order = [];
    dispatch.mockImplementation(async () => order.push('updateInbox'));
    InboxesAPI.setWhatsappCallbackPermission.mockImplementation(async () =>
      order.push('callbackPermission')
    );
    const wrapper = mountPage({
      provider_config: {
        calling_enabled: true,
        callback_permission_enabled: true,
      },
    });
    const option = label =>
      wrapper
        .findAllComponents(CallSettingsOption)
        .find(
          component =>
            component.props('label') === `INBOX_MGMT.CALL_SETTINGS.${label}`
        );

    expect(
      option('CALLING_CUSTOMERS.CALLBACK_PERMISSION').find('input').element
        .checked
    ).toBe(true);

    await option('CALLING_CUSTOMERS.CALLBACK_PERMISSION')
      .find('input')
      .setValue(false);
    await option('UNANSWERED.WHATSAPP_SEND').find('input').setValue(true);
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setWhatsappCallbackPermission).toHaveBeenCalledWith(
      52,
      false
    );
    expect(order.slice(0, 2)).toEqual(['updateInbox', 'callbackPermission']);
  });

  it('shows the saved missed-call message', () => {
    const wrapper = mountPage({
      provider_config: {
        calling_enabled: true,
        missed_call_message_enabled: true,
        missed_call_message: 'Reply here',
      },
    });

    expect(wrapper.find('#call-missed-message-52').element.value).toBe(
      'Reply here'
    );
  });

  it('limits the missed-call message to what the server accepts and shows the count', () => {
    const wrapper = mountPage({
      provider_config: {
        calling_enabled: true,
        missed_call_message_enabled: true,
        missed_call_message: 'Reply here',
      },
    });

    expect(
      wrapper.find('#call-missed-message-52').attributes('maxlength')
    ).toBe('1000');
    expect(wrapper.text()).toContain('10 / 1000');
  });

  it('applies business hours with the toggle Twilio uses, without an out-of-hours message', () => {
    const wrapper = mountPage({ business_hours_calls_enabled: true });

    expect(businessHoursSwitch(wrapper).attributes('aria-checked')).toBe(
      'true'
    );
    expect(wrapper.text()).toContain(outOfHoursKey('WHATSAPP_APPLY_HELP'));
    expect(wrapper.text()).toContain('09:00–17:00 · America/Los_Angeles');
    expect(wrapper.find('#call-out-of-hours-message-52').exists()).toBe(false);
  });

  it('opens the Business hours tab from the hours summary', async () => {
    const wrapper = mountPage({ business_hours_calls_enabled: true });
    const editHours = wrapper
      .findComponent(CallBusinessHours)
      .findAll('button')
      .at(-1);

    await editHours.trigger('click');

    expect(wrapper.emitted('openBusinessHours')).toHaveLength(1);
  });

  it('saves who rings and business hours through the same endpoint as Twilio', async () => {
    const wrapper = mountPage();
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();

    await wrapper.find('#call-routing-sequential-52').setValue(true);
    await businessHoursSwitch(wrapper).trigger('click');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setCallRouting).toHaveBeenCalledWith(
      52,
      expect.objectContaining({
        ringStrategy: 'sequential',
        ringStepSeconds: 20,
        businessHoursCallsEnabled: true,
      })
    );
    expect(dispatch).toHaveBeenCalledWith('inboxes/getItem', 52);
  });

  it('can save again when refreshing the inbox fails', async () => {
    dispatch.mockRejectedValue(new Error('offline'));
    const wrapper = mountPage();

    await wrapper.find('#call-routing-sequential-52').setValue(true);
    await saveButton(wrapper).trigger('click');
    await flushPromises();
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setCallRouting).toHaveBeenCalledTimes(2);
  });

  it('keeps calling off once turned off, even if refreshing the inbox fails', async () => {
    dispatch.mockRejectedValue(new Error('offline'));
    const wrapper = mountPage();

    await callingSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE');
    expect(wrapper.find('#call-routing-sequential-52').exists()).toBe(false);
  });

  it('saves the permission message before business hours, so it cannot undo them', async () => {
    const order = [];
    dispatch.mockImplementation(action => {
      order.push(action);
      return Promise.resolve({});
    });
    InboxesAPI.setCallRouting.mockImplementation(() => {
      order.push('setCallRouting');
      return Promise.resolve({});
    });
    const wrapper = mountPage();

    await businessHoursSwitch(wrapper).trigger('click');
    await wrapper.find('#call-permission-request-52').setValue('Can we call?');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(order.slice(0, 2)).toEqual([
      'inboxes/updateInbox',
      'setCallRouting',
    ]);
  });

  it('saves the permission message', async () => {
    const wrapper = mountPage();
    await wrapper
      .find('#call-permission-request-52')
      .setValue(' Can we call? ');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      channel: {
        provider_config: {
          ...inbox.provider_config,
          call_permission_request_body: 'Can we call?',
          missed_call_message_enabled: false,
          missed_call_message: null,
          call_recording_purpose: null,
          call_recording_announcement_language: 'en',
          recording_enabled: true,
          transcription_enabled: true,
        },
      },
    });
    expect(InboxesAPI.setCallRouting).not.toHaveBeenCalled();
  });

  it('saves why calls are recorded and the language WhatsApp announces it in', async () => {
    const wrapper = mountPage();
    await wrapper
      .find('#call-recording-purpose-52')
      .setValue(' improving our service ');
    await wrapper
      .get(
        'select[aria-label="INBOX_MGMT.CALL_SETTINGS.RECORDING_ANNOUNCEMENT.LANGUAGE"]'
      )
      .setValue('pt');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      channel: {
        provider_config: expect.objectContaining({
          call_recording_purpose: 'improving our service',
          call_recording_announcement_language: 'pt',
        }),
      },
    });
    expect(InboxesAPI.setCallRecording).not.toHaveBeenCalled();
  });

  it('asks for a purpose in the announcement language when it is not English', async () => {
    const wrapper = mountPage();
    await wrapper
      .get(
        'select[aria-label="INBOX_MGMT.CALL_SETTINGS.RECORDING_ANNOUNCEMENT.LANGUAGE"]'
      )
      .setValue('hi');

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.CALL_SETTINGS.RECORDING_ANNOUNCEMENT.PURPOSE_REQUIRED'
    );
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();

    await wrapper
      .find('#call-recording-purpose-52')
      .setValue('local testing ke liye');

    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.CALL_SETTINGS.RECORDING_ANNOUNCEMENT.PURPOSE_REQUIRED'
    );
    expect(saveButton(wrapper).attributes('disabled')).toBeUndefined();
  });

  it('saves recording off with a cleared non-English purpose, checking the purpose against the final state', async () => {
    const wrapper = mountPage({
      provider_config: {
        calling_enabled: true,
        call_recording_purpose: 'local testing ke liye',
        call_recording_announcement_language: 'hi',
      },
    });
    await wrapper.find('#call-recording-purpose-52').setValue('');
    const record = wrapper
      .findAllComponents(CallSettingsOption)
      .find(
        option =>
          option.props('label') === 'INBOX_MGMT.CALL_SETTINGS.AFTER_CALL.RECORD'
      );
    await record.find('input').setValue(false);

    expect(saveButton(wrapper).attributes('disabled')).toBeUndefined();
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith(
      'inboxes/updateInbox',
      expect.objectContaining({
        channel: {
          provider_config: expect.objectContaining({
            call_recording_purpose: null,
            recording_enabled: false,
          }),
        },
      })
    );
    expect(InboxesAPI.setCallRecording).toHaveBeenCalled();
  });

  it('hides the recording announcement while recording is off', () => {
    const wrapper = mountPage({ recording_enabled: false });

    expect(wrapper.find('#call-recording-purpose-52').exists()).toBe(false);
  });

  it('saves the permission message before the call settings, so its whole provider_config does not overwrite them', async () => {
    const wrapper = mountPage();
    await wrapper.find('#call-routing-sequential-52').setValue(true);
    await wrapper.find('#call-permission-request-52').setValue('Can we call?');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    const updateInboxOrder =
      dispatch.mock.invocationCallOrder[
        dispatch.mock.calls.findIndex(
          ([action]) => action === 'inboxes/updateInbox'
        )
      ];
    const [routingOrder] = InboxesAPI.setCallRouting.mock.invocationCallOrder;
    expect(updateInboxOrder).toBeLessThan(routingOrder);
  });

  it('turns WhatsApp calling off straight away', async () => {
    const wrapper = mountPage();
    await callingSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.disableWhatsappCalling).toHaveBeenCalledWith(52);
  });

  it("explains why calling couldn't be turned on when WhatsApp refuses the hours", async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { data: { message: 'Invalid timezone_id' } },
    });
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });

    await callingSwitch(wrapper).trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Invalid timezone_id');
    expect(callingSwitch(wrapper).attributes('aria-checked')).toBe('false');
  });

  it('keeps the same calling switch when enabled and reveals the incoming-call option', async () => {
    const wrapper = mountPage({ provider_config: { calling_enabled: false } });
    const callingCard = wrapper.getComponent(SettingsToggleSection);
    const toggle = callingSwitch(wrapper);
    const incomingLabel = callingKey('WHATSAPP_ACCEPT_INCOMING');

    expect(toggle.attributes('aria-checked')).toBe('false');
    expect(callingCard.find('input[type="checkbox"]').exists()).toBe(false);

    await toggle.trigger('click');
    await flushPromises();

    expect(InboxesAPI.enableWhatsappCalling).toHaveBeenCalledWith(52);
    expect(callingSwitch(wrapper).element).toBe(toggle.element);
    expect(toggle.attributes('aria-checked')).toBe('true');
    expect(callingCard.text()).toContain(incomingLabel);
    expect(callingCard.find('#call-routing-sequential-52').exists()).toBe(
      false
    );
    expect(wrapper.text()).not.toContain(callingKey('META_ON'));
  });

  it('saves the incoming-call preference independently of the main calling switch', async () => {
    const wrapper = mountPage();
    const incoming = wrapper
      .findAllComponents(CallSettingsOption)
      .find(
        option =>
          option.props('label') === callingKey('WHATSAPP_ACCEPT_INCOMING')
      );

    await incoming.get('input').setValue(false);
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(52, false);
    expect(InboxesAPI.disableWhatsappCalling).not.toHaveBeenCalled();
    expect(callingSwitch(wrapper).attributes('aria-checked')).toBe('true');
  });

  describe('when WhatsApp may have other hours', () => {
    const applied = { business_hours_calls_enabled: true };
    const differKey = outOfHoursKey('WHATSAPP_HOURS_DIFFER');
    const appliedKey = outOfHoursKey('WHATSAPP_HOURS_APPLIED');

    it('checks WhatsApp when the tab opens and offers to apply the inbox hours', async () => {
      InboxesAPI.getWhatsappCallHours.mockResolvedValue({
        data: { matches_whatsapp: false },
      });
      const wrapper = mountPage(applied);
      await flushPromises();

      expect(InboxesAPI.getWhatsappCallHours).toHaveBeenCalledWith(52);
      expect(wrapper.text()).toContain(differKey);

      await wrapper.find('.bg-n-amber-2 button').trigger('click');
      await flushPromises();

      expect(InboxesAPI.applyWhatsappCallHours).toHaveBeenCalledWith(52);
      expect(wrapper.text()).not.toContain(differKey);
      expect(wrapper.text()).toContain(appliedKey);
    });

    it('says the hours are applied when WhatsApp has the inbox hours', async () => {
      InboxesAPI.getWhatsappCallHours.mockResolvedValue({
        data: { matches_whatsapp: true },
      });
      const wrapper = mountPage(applied);
      await flushPromises();

      expect(wrapper.text()).toContain(appliedKey);
      expect(wrapper.text()).not.toContain(differKey);
    });

    it('shows the check and the update while they run', async () => {
      let finishCheck;
      InboxesAPI.getWhatsappCallHours.mockReturnValue(
        new Promise(resolve => {
          finishCheck = resolve;
        })
      );
      const wrapper = mountPage(applied);
      await flushPromises();

      expect(wrapper.text()).toContain(
        outOfHoursKey('WHATSAPP_HOURS_CHECKING')
      );

      finishCheck({ data: { matches_whatsapp: false } });
      await flushPromises();
      InboxesAPI.applyWhatsappCallHours.mockReturnValue(new Promise(() => {}));
      await wrapper.find('.bg-n-amber-2 button').trigger('click');

      expect(wrapper.text()).toContain(
        outOfHoursKey('WHATSAPP_HOURS_APPLYING')
      );
      expect(wrapper.text()).not.toContain(differKey);
    });

    it('claims nothing when WhatsApp cannot be reached', async () => {
      InboxesAPI.getWhatsappCallHours.mockRejectedValue(new Error('down'));
      const wrapper = mountPage(applied);
      await flushPromises();

      expect(wrapper.text()).not.toContain(appliedKey);
      expect(wrapper.text()).not.toContain(differKey);
    });

    it('does not check while calling is off', async () => {
      mountPage({ provider_config: { calling_enabled: false } });
      await flushPromises();

      expect(InboxesAPI.getWhatsappCallHours).not.toHaveBeenCalled();
    });

    it('offers to turn call hours off when WhatsApp still applies them but the inbox does not', async () => {
      InboxesAPI.getWhatsappCallHours.mockResolvedValue({
        data: { matches_whatsapp: false },
      });
      const wrapper = mountPage();
      await flushPromises();

      expect(wrapper.text()).toContain(
        outOfHoursKey('WHATSAPP_HOURS_STILL_ON')
      );
      expect(wrapper.text()).not.toContain(differKey);

      await wrapper.find('.bg-n-amber-2 button').trigger('click');
      await flushPromises();

      expect(InboxesAPI.applyWhatsappCallHours).toHaveBeenCalledWith(52);
      expect(wrapper.text()).not.toContain(
        outOfHoursKey('WHATSAPP_HOURS_STILL_ON')
      );
      expect(wrapper.text()).not.toContain(appliedKey);
    });

    it('keeps the note when WhatsApp refuses the inbox hours', async () => {
      InboxesAPI.getWhatsappCallHours.mockResolvedValue({
        data: { matches_whatsapp: false },
      });
      InboxesAPI.applyWhatsappCallHours.mockRejectedValue({
        response: { data: { message: 'Invalid timezone_id' } },
      });
      const wrapper = mountPage(applied);
      await flushPromises();

      await wrapper.find('.bg-n-amber-2 button').trigger('click');
      await flushPromises();

      expect(alert).toHaveBeenCalledWith('Invalid timezone_id');
      expect(wrapper.text()).toContain(differKey);
    });
  });
});
