import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import InboxesAPI from 'dashboard/api/inboxes';
import SigningKeys from '../components/SigningKeys.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({
    replaceInstallationName: text => `branded ${text}`,
  }),
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
  I18nT: {
    props: ['keypath'],
    template: '<span>{{ keypath }} <slot name="suffix" /></span>',
  },
}));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    getSigningKeys: vi.fn(),
    createSigningKey: vi.fn(),
    deleteSigningKey: vi.fn(),
  },
}));

const signingKey = { id: 7, secret_suffix: 'wxyz', created_at: 1796000000 };

const mountComponent = (inbox = { id: 2 }) =>
  mount(SigningKeys, {
    props: { inbox },
    global: {
      mocks: {
        $t: (key, params) =>
          params ? `${key} ${JSON.stringify(params)}` : key,
      },
      stubs: {
        NextButton: {
          props: ['label', 'disabled'],
          emits: ['click'],
          template:
            '<button :disabled="disabled" @click="$emit(\'click\')">{{ label }}</button>',
        },
        Dialog: {
          emits: ['confirm'],
          methods: { open: vi.fn(), close: vi.fn() },
          template: '<div class="dialog" @click="$emit(\'confirm\')" />',
        },
      },
    },
  });

const deferred = () => {
  let resolve;
  const promise = new Promise(done => {
    resolve = done;
  });
  return { promise, resolve };
};

const buttonWithLabel = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

describe('SigningKeys', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    InboxesAPI.getSigningKeys.mockResolvedValue({
      data: { payload: [signingKey], meta: { max_keys: 2 } },
    });
  });

  it('lists the keys of the inbox by the end of their secret', async () => {
    const wrapper = mountComponent();
    await flushPromises();

    expect(InboxesAPI.getSigningKeys).toHaveBeenCalledWith(2, {
      signal: expect.any(AbortSignal),
    });
    expect(wrapper.find('li code').text()).toBe('wxyz');
  });

  it('explains how to change keys while the inbox has room for another', async () => {
    const wrapper = mountComponent();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ROTATE.HINT'
    );
    expect(
      buttonWithLabel(
        wrapper,
        'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
      ).attributes('disabled')
    ).toBeUndefined();
  });

  it('stops adding keys once the inbox has as many as the server allows', async () => {
    InboxesAPI.getSigningKeys.mockResolvedValue({
      data: {
        payload: [signingKey, { ...signingKey, id: 8, secret_suffix: 'abcd' }],
        meta: { max_keys: 2 },
      },
    });
    const wrapper = mountComponent();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ROTATE.AT_LIMIT {"limit":2}'
    );
    expect(
      buttonWithLabel(
        wrapper,
        'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
      ).attributes('disabled')
    ).toBeDefined();
  });

  it('offers to add the first key when the inbox has none', async () => {
    InboxesAPI.getSigningKeys.mockResolvedValue({
      data: { payload: [], meta: { max_keys: 2 } },
    });
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...signingKey, secret: 'full-secret-wxyz' },
    });
    const wrapper = mountComponent();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.EMPTY.TITLE'
    );

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await flushPromises();

    expect(InboxesAPI.createSigningKey).toHaveBeenCalledWith(2);
  });

  it('shows the secret of a new key until the admin closes it', async () => {
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...signingKey, secret: 'full-secret-wxyz' },
    });
    const wrapper = mountComponent();
    await flushPromises();

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await flushPromises();

    expect(InboxesAPI.createSigningKey).toHaveBeenCalledWith(2);
    expect(wrapper.text()).toContain('full-secret-wxyz');
    expect(wrapper.text()).toContain(
      'branded INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DESCRIPTION'
    );

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DONE'
    ).trigger('click');

    expect(wrapper.text()).not.toContain('full-secret-wxyz');
  });

  it('does not add another key until the admin closes the new secret', async () => {
    InboxesAPI.getSigningKeys.mockResolvedValueOnce({
      data: { payload: [], meta: { max_keys: 2 } },
    });
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...signingKey, secret: 'full-secret-wxyz' },
    });
    const wrapper = mountComponent();
    await flushPromises();

    const addButton = () =>
      buttonWithLabel(
        wrapper,
        'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
      );
    await addButton().trigger('click');
    await flushPromises();

    expect(addButton().attributes('disabled')).toBeDefined();

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DONE'
    ).trigger('click');

    expect(addButton().attributes('disabled')).toBeUndefined();
  });

  it('shows the reason the server gives when it does not add a key', async () => {
    InboxesAPI.createSigningKey.mockRejectedValue({
      response: {
        data: { message: 'An inbox can have at most 2 signing keys' },
      },
    });
    const wrapper = mountComponent();
    await flushPromises();

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'An inbox can have at most 2 signing keys'
    );
  });

  it('deletes a key once the admin confirms', async () => {
    InboxesAPI.deleteSigningKey.mockResolvedValue({});
    const wrapper = mountComponent();
    await flushPromises();

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.BUTTON'
    ).trigger('click');
    expect(InboxesAPI.deleteSigningKey).not.toHaveBeenCalled();

    await wrapper.find('.dialog').trigger('click');
    await flushPromises();

    expect(InboxesAPI.deleteSigningKey).toHaveBeenCalledWith(2, 7);
    expect(InboxesAPI.getSigningKeys).toHaveBeenCalledTimes(2);
  });

  it('hides the secret of a new key once that key is deleted', async () => {
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...signingKey, secret: 'full-secret-wxyz' },
    });
    InboxesAPI.deleteSigningKey.mockResolvedValue({});
    const wrapper = mountComponent();
    await flushPromises();

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await flushPromises();
    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.BUTTON'
    ).trigger('click');
    await wrapper.find('.dialog').trigger('click');
    await flushPromises();

    expect(wrapper.text()).not.toContain('full-secret-wxyz');
  });

  it('keeps the new secret and its delete dialog when an older key finishes deleting', async () => {
    const newKey = { ...signingKey, id: 8, secret_suffix: 'abcd' };
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...newKey, secret: 'full-secret-abcd' },
    });
    InboxesAPI.getSigningKeys
      .mockResolvedValueOnce({
        data: { payload: [signingKey], meta: { max_keys: 2 } },
      })
      .mockResolvedValue({
        data: { payload: [signingKey, newKey], meta: { max_keys: 2 } },
      });
    const wrapper = mountComponent();
    await flushPromises();
    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await flushPromises();

    const deleteRequest = deferred();
    InboxesAPI.deleteSigningKey.mockReturnValue(deleteRequest.promise);
    const deleteButtons = () =>
      wrapper
        .findAll('button')
        .filter(
          button =>
            button.text() ===
            'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DELETE.BUTTON'
        );
    await deleteButtons()[0].trigger('click');
    await wrapper.find('.dialog').trigger('click');
    // The admin cancels the pending dialog and opens it for the new key
    await deleteButtons()[1].trigger('click');
    deleteRequest.resolve({});
    await flushPromises();

    expect(InboxesAPI.deleteSigningKey).toHaveBeenCalledWith(2, 7);
    expect(wrapper.text()).toContain('full-secret-abcd');
    const { close } = wrapper.findComponent('.dialog').vm.$options.methods;
    expect(close).not.toHaveBeenCalled();
  });

  it('loads the keys of another inbox when the admin opens it', async () => {
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...signingKey, secret: 'full-secret-wxyz' },
    });
    const wrapper = mountComponent();
    await flushPromises();
    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await flushPromises();

    await wrapper.setProps({ inbox: { id: 5 } });
    await flushPromises();

    expect(InboxesAPI.getSigningKeys).toHaveBeenLastCalledWith(5, {
      signal: expect.any(AbortSignal),
    });
    expect(wrapper.text()).not.toContain('full-secret-wxyz');
  });

  it('ignores the keys of an inbox the admin has left', async () => {
    const firstInboxRequest = deferred();
    // Like axios, the request rejects once its signal aborts
    InboxesAPI.getSigningKeys
      .mockImplementationOnce(
        (inboxId, { signal } = {}) =>
          new Promise((resolve, reject) => {
            signal?.addEventListener('abort', () =>
              reject(new DOMException('Aborted', 'AbortError'))
            );
            firstInboxRequest.promise.then(resolve);
          })
      )
      .mockResolvedValueOnce({
        data: {
          payload: [{ ...signingKey, id: 9, secret_suffix: 'next' }],
          meta: { max_keys: 2 },
        },
      });
    const wrapper = mountComponent();

    await wrapper.setProps({ inbox: { id: 5 } });
    await flushPromises();
    firstInboxRequest.resolve({
      data: { payload: [signingKey], meta: { max_keys: 2 } },
    });
    await flushPromises();

    expect(wrapper.find('li code').text()).toBe('next');
    expect(wrapper.findAll('li')).toHaveLength(1);
  });

  it('creates one key when the admin clicks Add key twice', async () => {
    InboxesAPI.getSigningKeys.mockResolvedValue({
      data: { payload: [], meta: { max_keys: 2 } },
    });
    const createRequest = deferred();
    InboxesAPI.createSigningKey.mockReturnValue(createRequest.promise);
    const wrapper = mountComponent();
    await flushPromises();
    const addButton = buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    );

    // Both clicks land before Vue renders the disabled state
    addButton.element.click();
    addButton.element.click();
    await nextTick();
    expect(addButton.attributes('disabled')).toBeDefined();
    createRequest.resolve({ data: { ...signingKey, secret: 'full-secret' } });
    await flushPromises();

    expect(InboxesAPI.createSigningKey).toHaveBeenCalledTimes(1);
  });

  it('does not show a new secret in an inbox the admin opened while it was created', async () => {
    const createRequest = deferred();
    InboxesAPI.createSigningKey.mockReturnValue(createRequest.promise);
    const wrapper = mountComponent();
    await flushPromises();

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.ADD.BUTTON'
    ).trigger('click');
    await wrapper.setProps({ inbox: { id: 5 } });
    createRequest.resolve({ data: { ...signingKey, secret: 'full-secret' } });
    await flushPromises();

    expect(wrapper.text()).not.toContain('full-secret');
  });
});
