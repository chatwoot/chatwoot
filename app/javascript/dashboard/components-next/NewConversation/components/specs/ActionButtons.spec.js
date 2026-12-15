import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ActionButtons from '../ActionButtons.vue';

vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    fetchSignatureFlagFromUISettings: () => false,
    setSignatureFlagForInbox: vi.fn(),
    isEditorHotKeyEnabled: () => false,
  }),
}));

vi.mock('dashboard/composables/useFileUpload', () => ({
  useFileUpload: () => ({ onFileUpload: vi.fn() }),
}));

vi.mock(
  'dashboard/components-next/emoji-icon-picker/EmojiIconPicker.vue',
  () => ({
    __esModule: true,
    default: { template: '<div role="dialog"><input /></div>' },
  })
);

withFullI18n();

const pressEscape = () =>
  document.body.dispatchEvent(
    new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })
  );

describe('ActionButtons', () => {
  it('closes the open emoji picker on Escape before the key reaches the window around it', async () => {
    const windowAroundIt = vi.fn();
    document.addEventListener('keydown', windowAroundIt);
    const wrapper = mount(ActionButtons, { attachTo: document.body });

    await wrapper.find('button').trigger('click');
    await flushPromises();
    pressEscape();
    await flushPromises();

    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
    expect(windowAroundIt).not.toHaveBeenCalled();

    pressEscape();

    expect(windowAroundIt).toHaveBeenCalledTimes(1);

    document.removeEventListener('keydown', windowAroundIt);
  });
});
