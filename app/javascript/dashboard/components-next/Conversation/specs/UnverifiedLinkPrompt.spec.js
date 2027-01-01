import { mount } from '@vue/test-utils';
import { defineComponent, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import UnverifiedLinkPrompt from '../UnverifiedLinkPrompt.vue';

const isUnverifiedSession = ref(true);
const openDialog = vi.fn();
const closeDialog = vi.fn();
const uiSettings = ref({});
const updateUISettings = vi.fn();

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref({}),
}));

vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/composables/useSessionVerification', () => ({
  useSessionVerification: () => ({ isUnverifiedSession }),
}));

vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings, updateUISettings }),
}));

withFullI18n();

const DialogStub = defineComponent({
  setup(_props, { expose }) {
    expose({ open: openDialog, close: closeDialog });
  },
  template: '<div><slot /></div>',
});

describe('UnverifiedLinkPrompt', () => {
  let wrapper;

  const mountPrompt = () => {
    wrapper = mount(UnverifiedLinkPrompt, {
      global: { stubs: { Dialog: DialogStub } },
    });
  };

  const clickLink = (
    href,
    text = href,
    { type = 'click', button = 0 } = {}
  ) => {
    const anchor = document.createElement('a');
    anchor.href = href;
    anchor.textContent = text;
    const event = new MouseEvent(type, { cancelable: true, button });
    Object.defineProperty(event, 'target', { value: anchor });
    wrapper.vm.interceptClick(event);
    return event;
  };

  beforeEach(() => {
    isUnverifiedSession.value = true;
    uiSettings.value = {};
    updateUISettings.mockClear();
    openDialog.mockClear();
    closeDialog.mockClear();
  });

  it('holds an external link from an unverified visitor and shows where it goes', async () => {
    mountPrompt();
    const event = clickLink('https://evil.example/login', 'help.acme.com');
    await wrapper.vm.$nextTick();

    expect(event.defaultPrevented).toBe(true);
    expect(openDialog).toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'The link text shows help.acme.com, but the link goes to evil.example.'
    );
    expect(
      wrapper.findComponent(DialogStub).attributes('confirm-button-label')
    ).toBe('Open evil.example');
  });

  it('opens the link in a new tab once the agent confirms', async () => {
    const openWindow = vi.spyOn(window, 'open').mockImplementation(() => null);
    mountPrompt();
    clickLink('https://evil.example/login');

    await wrapper.findComponent(DialogStub).vm.$emit('confirm');

    expect(openWindow).toHaveBeenCalledWith(
      'https://evil.example/login',
      '_blank',
      'noopener,noreferrer'
    );
    expect(closeDialog).toHaveBeenCalled();
  });

  it('copies the full link from the preview', async () => {
    mountPrompt();
    clickLink('https://evil.example/login?next=/account');
    await wrapper.vm.$nextTick();

    await wrapper.find('button').trigger('click');

    expect(copyTextToClipboard).toHaveBeenCalledWith(
      'https://evil.example/login?next=/account'
    );
  });

  it('lets the link open when the visitor is verified', () => {
    isUnverifiedSession.value = false;
    mountPrompt();
    const event = clickLink('https://evil.example/login');

    expect(event.defaultPrevented).toBe(false);
    expect(openDialog).not.toHaveBeenCalled();
  });

  it('lets links to this installation open', () => {
    mountPrompt();
    const event = clickLink(`${window.location.origin}/app/accounts/1`);

    expect(event.defaultPrevented).toBe(false);
    expect(openDialog).not.toHaveBeenCalled();
  });
  it('holds a middle click on an external link', () => {
    mountPrompt();
    const event = clickLink('https://evil.example/login', undefined, {
      type: 'auxclick',
      button: 1,
    });

    expect(event.defaultPrevented).toBe(true);
    expect(openDialog).toHaveBeenCalled();
  });

  it('leaves a right click alone so the context menu still opens', () => {
    mountPrompt();
    const event = clickLink('https://evil.example/login', undefined, {
      type: 'auxclick',
      button: 2,
    });

    expect(event.defaultPrevented).toBe(false);
    expect(openDialog).not.toHaveBeenCalled();
  });

  it('remembers the host when the agent asks not to be asked again', async () => {
    vi.spyOn(window, 'open').mockImplementation(() => null);
    uiSettings.value = { trusted_link_hosts: ['acme.com'] };
    mountPrompt();
    clickLink('https://evil.example/login');
    await wrapper.vm.$nextTick();

    await wrapper.find('input[type="checkbox"]').setValue(true);
    await wrapper.findComponent(DialogStub).vm.$emit('confirm');

    expect(updateUISettings).toHaveBeenCalledWith({
      trusted_link_hosts: ['acme.com', 'evil.example'],
    });
  });

  it('does not remember the host unless the agent asks', async () => {
    vi.spyOn(window, 'open').mockImplementation(() => null);
    mountPrompt();
    clickLink('https://evil.example/login');

    await wrapper.findComponent(DialogStub).vm.$emit('confirm');

    expect(updateUISettings).not.toHaveBeenCalled();
  });

  it('opens links to a trusted host without asking', () => {
    uiSettings.value = { trusted_link_hosts: ['evil.example'] };
    mountPrompt();
    const event = clickLink('https://evil.example/login');

    expect(event.defaultPrevented).toBe(false);
    expect(openDialog).not.toHaveBeenCalled();
  });

  it('still asks for a trusted host when the link text names another site', async () => {
    uiSettings.value = { trusted_link_hosts: ['evil.example'] };
    mountPrompt();
    const event = clickLink('https://evil.example/login', 'help.acme.com');
    await wrapper.vm.$nextTick();

    expect(event.defaultPrevented).toBe(true);
    expect(openDialog).toHaveBeenCalled();
    expect(wrapper.find('input[type="checkbox"]').exists()).toBe(false);
  });
});
