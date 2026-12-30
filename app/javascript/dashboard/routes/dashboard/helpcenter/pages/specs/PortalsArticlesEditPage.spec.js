import { flushPromises, shallowMount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import articlesAPI from 'dashboard/api/helpCenter/articles';
import PortalsArticlesEditPage from '../PortalsArticlesEditPage.vue';

vi.mock('vue-router', () => ({ useRoute: vi.fn(), useRouter: vi.fn() }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/store', () => ({
  useStore: vi.fn(),
  useMapGetter: vi.fn(),
}));
vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
  useTrack: vi.fn(),
}));
vi.mock('dashboard/api/helpCenter/articles', () => ({
  default: { getPreviewToken: vi.fn() },
}));
vi.mock(
  'dashboard/components-next/HelpCenter/Pages/ArticleEditorPage/ArticleEditor.vue',
  () => ({ default: { name: 'ArticleEditor', template: '<div />' } })
);

const makeArticle = id => ({
  id,
  slug: `article-${id}`,
  status: 'draft',
  category: { slug: 'general', locale: 'en' },
});

describe('PortalsArticlesEditPage signed previews', () => {
  let route;
  let dispatch;
  let open;
  let previewTab;
  let wrapper;

  beforeEach(() => {
    vi.stubGlobal('chatwootConfig', { hostURL: 'https://app.example.com' });
    route = reactive({ params: { articleSlug: '1', portalSlug: 'help' } });
    dispatch = vi.fn().mockResolvedValue({});
    useRoute.mockReturnValue(route);
    useRouter.mockReturnValue({ push: vi.fn() });
    useStore.mockReturnValue({ dispatch });
    useMapGetter.mockImplementation(key =>
      ref(key === 'articles/articleById' ? makeArticle : () => ({}))
    );
    articlesAPI.getPreviewToken.mockImplementation(({ id }) =>
      Promise.resolve({ data: { preview_token: `token-${id}` } })
    );
    previewTab = { location: { replace: vi.fn() }, close: vi.fn(), opener: {} };
    open = vi.spyOn(window, 'open').mockReturnValue(previewTab);
  });

  afterEach(() => {
    wrapper?.unmount();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it.each(['draft', 'archived'])(
    'fetches a fresh token on click for a %s article',
    async status => {
      useMapGetter.mockImplementation(key =>
        ref(
          key === 'articles/articleById'
            ? id => ({ ...makeArticle(id), status })
            : () => ({})
        )
      );
      wrapper = shallowMount(PortalsArticlesEditPage);
      await flushPromises();
      expect(dispatch).toHaveBeenCalledWith('articles/show', {
        id: '1',
        portalSlug: 'help',
      });
      expect(articlesAPI.getPreviewToken).not.toHaveBeenCalled();

      wrapper
        .findComponent({ name: 'ArticleEditor' })
        .vm.$emit('previewArticle');
      expect(open).toHaveBeenCalledWith('about:blank', '_blank');
      expect(previewTab.opener).toBeNull();
      await flushPromises();

      expect(articlesAPI.getPreviewToken).toHaveBeenCalledWith({
        id: '1',
        portalSlug: 'help',
      });
      expect(previewTab.location.replace).toHaveBeenCalledWith(
        'https://app.example.com/hc/help/articles/article-1?preview_token=token-1'
      );
    }
  );

  it('fetches a new token after the editor stays open for more than an hour', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    articlesAPI.getPreviewToken
      .mockResolvedValueOnce({ data: { preview_token: 'first-token' } })
      .mockResolvedValueOnce({ data: { preview_token: 'fresh-token' } });
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();

    vi.setSystemTime(new Date(Date.now() + 61 * 60 * 1000));
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();

    expect(articlesAPI.getPreviewToken).toHaveBeenCalledTimes(2);
    expect(previewTab.location.replace).toHaveBeenLastCalledWith(
      'https://app.example.com/hc/help/articles/article-1?preview_token=fresh-token'
    );
  });

  it('opens the tab before a slow request and preserves the clicked article after navigation', async () => {
    let resolveToken;
    articlesAPI.getPreviewToken.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          resolveToken = resolve;
        })
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');

    expect(open).toHaveBeenCalledTimes(1);
    expect(previewTab.location.replace).not.toHaveBeenCalled();
    route.params.articleSlug = '2';
    await flushPromises();
    expect(dispatch).toHaveBeenLastCalledWith('articles/show', {
      id: '2',
      portalSlug: 'help',
    });
    resolveToken({ data: { preview_token: 'token-1' } });
    await flushPromises();

    expect(previewTab.location.replace).toHaveBeenCalledWith(
      'https://app.example.com/hc/help/articles/article-1?preview_token=token-1'
    );
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();
    expect(articlesAPI.getPreviewToken).toHaveBeenLastCalledWith({
      id: '2',
      portalSlug: 'help',
    });
    expect(previewTab.location.replace).toHaveBeenLastCalledWith(
      'https://app.example.com/hc/help/articles/article-2?preview_token=token-2'
    );
  });

  it('closes the blank tab on request failure and allows retrying', async () => {
    articlesAPI.getPreviewToken.mockRejectedValueOnce(new Error('Unavailable'));
    wrapper = shallowMount(PortalsArticlesEditPage);
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();

    expect(previewTab.close).toHaveBeenCalledOnce();
    expect(previewTab.location.replace).not.toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.PREVIEW_ERROR'
    );
    const retryTab = { location: { replace: vi.fn() }, close: vi.fn() };
    open.mockReturnValueOnce(retryTab);
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();

    expect(retryTab.location.replace).toHaveBeenCalledWith(
      'https://app.example.com/hc/help/articles/article-1?preview_token=token-1'
    );
  });

  it('shows a popup warning without requesting a token when the tab is blocked', async () => {
    open.mockReturnValueOnce(null);
    wrapper = shallowMount(PortalsArticlesEditPage);
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();

    expect(articlesAPI.getPreviewToken).not.toHaveBeenCalled();
    expect(useAlert).toHaveBeenCalledWith(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.HEADER.PREVIEW_POPUP_BLOCKED'
    );
  });

  it('opens published articles without requesting a preview token', async () => {
    useMapGetter.mockImplementation(key =>
      ref(
        key === 'articles/articleById'
          ? id => ({ ...makeArticle(id), status: 'published' })
          : () => ({})
      )
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    wrapper.findComponent({ name: 'ArticleEditor' }).vm.$emit('previewArticle');
    await flushPromises();

    expect(articlesAPI.getPreviewToken).not.toHaveBeenCalled();
    expect(previewTab.location.replace).toHaveBeenCalledWith(
      'https://app.example.com/hc/help/articles/article-1'
    );
  });

  it('skips autosaves while a version restore is in flight', async () => {
    let finishRestore;
    dispatch.mockImplementation(action =>
      action === 'articles/restoreVersion'
        ? new Promise(resolve => {
            finishRestore = resolve;
          })
        : Promise.resolve({})
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    const editor = wrapper.findComponent({ name: 'ArticleEditor' });

    editor.vm.$emit('restoreVersion', 7);
    editor.vm.$emit('saveArticle', { title: 'Old', content: 'Old text' });
    await flushPromises();
    expect(dispatch).not.toHaveBeenCalledWith(
      'articles/update',
      expect.anything()
    );

    finishRestore(1);
    await flushPromises();
    editor.vm.$emit('saveArticle', { title: 'New', content: 'New text' });
    await flushPromises();
    expect(dispatch).toHaveBeenCalledWith(
      'articles/update',
      expect.objectContaining({ articleId: '1' })
    );
  });

  it('saves edits held during a restore when the restore fails', async () => {
    let failRestore;
    dispatch.mockImplementation(action =>
      action === 'articles/restoreVersion'
        ? new Promise((_, reject) => {
            failRestore = reject;
          })
        : Promise.resolve({})
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    const editor = wrapper.findComponent({ name: 'ArticleEditor' });

    editor.vm.$emit('restoreVersion', 7);
    editor.vm.$emit('saveArticle', { title: 'Typed', content: 'Typed text' });
    await flushPromises();
    failRestore(new Error('Not found'));
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Not found');
    expect(dispatch).toHaveBeenCalledWith(
      'articles/update',
      expect.objectContaining({ articleId: '1' })
    );
  });

  it('saves metadata edits held during a successful restore without the text', async () => {
    let finishRestore;
    dispatch.mockImplementation(action =>
      action === 'articles/restoreVersion'
        ? new Promise(resolve => {
            finishRestore = resolve;
          })
        : Promise.resolve({})
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    const editor = wrapper.findComponent({ name: 'ArticleEditor' });

    editor.vm.$emit('restoreVersion', 7);
    editor.vm.$emit('saveArticle', { title: 'Typed', content: 'Typed text' });
    editor.vm.$emit('saveArticle', { slug: 'refunds' });
    await flushPromises();
    finishRestore(1);
    await flushPromises();

    const updates = dispatch.mock.calls.filter(
      ([action]) => action === 'articles/update'
    );
    expect(updates).toHaveLength(1);
    expect(updates[0][1]).toMatchObject({ slug: 'refunds' });
    expect(updates[0][1]).not.toHaveProperty('title');
    expect(updates[0][1]).not.toHaveProperty('draft_content');
  });

  it('saves held edits to the restored article after switching articles', async () => {
    let finishRestore;
    dispatch.mockImplementation(action =>
      action === 'articles/restoreVersion'
        ? new Promise(resolve => {
            finishRestore = resolve;
          })
        : Promise.resolve({})
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    const editor = wrapper.findComponent({ name: 'ArticleEditor' });

    editor.vm.$emit('restoreVersion', 7);
    editor.vm.$emit('saveArticle', { slug: 'refunds' });
    route.params.articleSlug = '2';
    await flushPromises();
    editor.vm.$emit('saveArticle', { title: 'Other article' });
    await flushPromises();
    finishRestore(1);
    await flushPromises();

    const updates = dispatch.mock.calls
      .filter(([action]) => action === 'articles/update')
      .map(([, payload]) => payload);
    expect(updates).toEqual([
      expect.objectContaining({ articleId: '2' }),
      expect.objectContaining({ articleId: '1', slug: 'refunds' }),
    ]);
    expect(updates[1]).not.toHaveProperty('title');
  });

  it('keeps held edits separate for overlapping restores', async () => {
    const pendingRestores = {};
    dispatch.mockImplementation((action, payload) =>
      action === 'articles/restoreVersion'
        ? new Promise(resolve => {
            pendingRestores[payload.articleId] = resolve;
          })
        : Promise.resolve({})
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    const editor = wrapper.findComponent({ name: 'ArticleEditor' });

    editor.vm.$emit('restoreVersion', 7);
    route.params.articleSlug = '2';
    await flushPromises();
    editor.vm.$emit('restoreVersion', 8);
    editor.vm.$emit('saveArticle', { slug: 'second' });
    pendingRestores['1'](1);
    await flushPromises();
    editor.vm.$emit('saveArticle', { slug: 'still-second' });
    pendingRestores['2'](2);
    await flushPromises();

    const updates = dispatch.mock.calls
      .filter(([action]) => action === 'articles/update')
      .map(([, payload]) => payload);
    expect(updates).toEqual([
      expect.objectContaining({ articleId: '2', slug: 'still-second' }),
    ]);
  });

  it('stages held text edits as a draft when the restore fails after the article leaves the store', async () => {
    const articleGetter = ref(id => ({
      ...makeArticle(id),
      status: 'published',
      title: 'Live title',
      content: 'Live text',
    }));
    useMapGetter.mockImplementation(key =>
      key === 'articles/articleById' ? articleGetter : ref(() => ({}))
    );
    let failRestore;
    dispatch.mockImplementation(action =>
      action === 'articles/restoreVersion'
        ? new Promise((_, reject) => {
            failRestore = reject;
          })
        : Promise.resolve({})
    );
    wrapper = shallowMount(PortalsArticlesEditPage);
    await flushPromises();
    const editor = wrapper.findComponent({ name: 'ArticleEditor' });

    editor.vm.$emit('restoreVersion', 7);
    editor.vm.$emit('saveArticle', { title: 'Typed', content: 'Typed text' });
    articleGetter.value = () => undefined;
    failRestore(new Error('Not found'));
    await flushPromises();

    const update = dispatch.mock.calls.find(
      ([action]) => action === 'articles/update'
    )[1];
    expect(update).toMatchObject({
      articleId: '1',
      draft_title: 'Typed',
      draft_content: 'Typed text',
    });
    expect(update).not.toHaveProperty('title');
    expect(update).not.toHaveProperty('content');
  });
});
