import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import ArticleEditor from '../ArticleEditor.vue';

vi.mock('vue-router', () => ({ onBeforeRouteLeave: vi.fn() }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const articleUiFlags = ref(() => ({ isUpdating: false }));
vi.mock('dashboard/composables/store.js', () => ({
  useMapGetter: () => articleUiFlags,
}));

const hasPendingUploads = vi.fn(() => false);
const closeHistoryPanel = vi.fn();

const stubs = {
  HelpCenterLayout: {
    template:
      '<div><slot name="header-actions" /><slot name="content" /></div>',
  },
  ArticleEditorHeader: true,
  ArticleDiffPanel: true,
  ArticleEditorControls: true,
  TextArea: {
    props: ['modelValue'],
    emits: ['update:modelValue'],
    template: '<textarea />',
  },
  ArticleVersionHistoryPanel: {
    name: 'ArticleVersionHistoryPanel',
    emits: ['restore'],
    setup(_, { expose }) {
      expose({ close: closeHistoryPanel });
    },
    template: '<div />',
  },
  FullEditor: {
    name: 'FullEditor',
    props: ['modelValue', 'uploadsBlockedMessage'],
    emits: ['update:modelValue'],
    setup(_, { expose }) {
      expose({ hasPendingUploads });
    },
    template: '<div />',
  },
};

const article = {
  id: 1,
  status: 'published',
  title: 'Refund policy',
  content: '30 days',
};

const mountEditor = (props = {}) =>
  mount(ArticleEditor, { props: { article, ...props }, global: { stubs } });

const restore = wrapper =>
  wrapper
    .findComponent({ name: 'ArticleVersionHistoryPanel' })
    .vm.$emit('restore', 7);

describe('ArticleEditor version restore', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    hasPendingUploads.mockReturnValue(false);
    articleUiFlags.value = () => ({ isUpdating: false });
    closeHistoryPanel.mockClear();
    useAlert.mockClear();
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  it('restores the version when nothing is saving or uploading', () => {
    const wrapper = mountEditor();

    restore(wrapper);

    expect(wrapper.emitted('restoreVersion')).toEqual([[7]]);
    expect(closeHistoryPanel).toHaveBeenCalled();
  });

  it('waits for an in-flight save', () => {
    const wrapper = mountEditor({ isUpdating: true });

    restore(wrapper);

    expect(wrapper.emitted('restoreVersion')).toBeUndefined();
    expect(useAlert).toHaveBeenCalledWith(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.SAVE_IN_PROGRESS'
    );
  });

  it('waits for a publish or discard request', () => {
    articleUiFlags.value = id => ({ isUpdating: id === 1 });
    const wrapper = mountEditor();

    restore(wrapper);

    expect(wrapper.emitted('restoreVersion')).toBeUndefined();
    expect(useAlert).toHaveBeenCalledWith(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.SAVE_IN_PROGRESS'
    );
  });

  it('waits for a queued autosave', () => {
    const wrapper = mountEditor();
    wrapper
      .findComponent(stubs.TextArea)
      .vm.$emit('update:modelValue', 'Refund policy v2');

    restore(wrapper);

    expect(wrapper.emitted('restoreVersion')).toBeUndefined();
    expect(useAlert).toHaveBeenCalledWith(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.SAVE_IN_PROGRESS'
    );
  });

  it('waits for pending uploads', () => {
    hasPendingUploads.mockReturnValue(true);
    const wrapper = mountEditor();

    restore(wrapper);

    expect(wrapper.emitted('restoreVersion')).toBeUndefined();
    expect(useAlert).toHaveBeenCalledWith(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.UPLOAD_IN_PROGRESS'
    );
    expect(closeHistoryPanel).not.toHaveBeenCalled();
  });

  it('blocks new uploads while a restore is in flight', async () => {
    const wrapper = mountEditor();
    const editor = () => wrapper.findComponent({ name: 'FullEditor' });
    expect(editor().props('uploadsBlockedMessage')).toBe('');

    await wrapper.setProps({ isRestoring: true });

    expect(editor().props('uploadsBlockedMessage')).toBe(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.RESTORE_IN_PROGRESS'
    );
  });
});
