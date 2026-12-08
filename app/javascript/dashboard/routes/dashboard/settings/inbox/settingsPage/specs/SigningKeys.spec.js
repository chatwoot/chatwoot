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
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
        Dialog: {
          emits: ['confirm'],
          methods: { open: vi.fn(), close: vi.fn() },
          template: '<div class="dialog" @click="$emit(\'confirm\')" />',
        },
      },
    },
  });

const buttonWithLabel = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

describe('SigningKeys', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    InboxesAPI.getSigningKeys.mockResolvedValue({
      data: { payload: [signingKey] },
    });
  });

  it('lists the keys of the inbox by the end of their secret', async () => {
    const wrapper = mountComponent();
    await flushPromises();

    expect(InboxesAPI.getSigningKeys).toHaveBeenCalledWith(2);
    expect(wrapper.text()).toContain('{"suffix":"wxyz"}');
  });

  it('uses the installation name in the copy', async () => {
    const wrapper = mountComponent();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'branded INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.DESCRIPTION'
    );
  });

  it('offers to add the first key when the inbox has none', async () => {
    InboxesAPI.getSigningKeys.mockResolvedValue({ data: { payload: [] } });
    InboxesAPI.createSigningKey.mockResolvedValue({
      data: { ...signingKey, secret: 'full-secret-wxyz' },
    });
    const wrapper = mountComponent();
    await flushPromises();

    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.EMPTY.TITLE'
    );
    expect(wrapper.text()).toContain(
      'branded INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.EMPTY.DESCRIPTION'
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

    await buttonWithLabel(
      wrapper,
      'INBOX_MGMT.SETTINGS_POPUP.SIGNED_IDENTITY.NEW_SECRET.DONE'
    ).trigger('click');

    expect(wrapper.text()).not.toContain('full-secret-wxyz');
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

    expect(InboxesAPI.getSigningKeys).toHaveBeenLastCalledWith(5);
    expect(wrapper.text()).not.toContain('full-secret-wxyz');
  });
});
