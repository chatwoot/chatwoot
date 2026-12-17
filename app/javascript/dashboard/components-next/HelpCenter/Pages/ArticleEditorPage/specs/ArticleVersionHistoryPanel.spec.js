import { mount, flushPromises } from '@vue/test-utils';
import { ref } from 'vue';
import ArticlesAPI from 'dashboard/api/helpCenter/articles';
import ArticleVersionHistoryPanel from '../ArticleVersionHistoryPanel.vue';

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { portalSlug: 'help' } }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const showPaywall = ref(false);
vi.mock('dashboard/composables/useArticleVersionHistory', () => ({
  useArticleVersionHistory: () => ({ showPaywall }),
}));
vi.mock('dashboard/api/helpCenter/articles', () => ({
  default: { getVersions: vi.fn(), getVersion: vi.fn() },
}));

const stubs = {
  SidePanel: {
    setup(_, { expose }) {
      expose({ open: vi.fn(), close: vi.fn() });
    },
    template: '<div><slot /><slot name="footer" /></div>',
  },
  Avatar: true,
  Spinner: true,
  ArticleDiffContent: true,
  ArticleVersionHistoryPaywall: {
    template: '<div class="version-history-paywall" />',
  },
  Button: {
    props: ['label'],
    template: '<button class="panel-button">{{ label }}</button>',
  },
};

const article = {
  id: 1,
  status: 'published',
  title: 'Refund policy',
  content: '30 days',
};

const versions = [
  { id: 2, title: 'Refund policy', created_at: 1765267200, user: null },
  { id: 1, title: 'Refunds', created_at: 1765180800, user: null },
];

const deferred = () => {
  let resolve;
  const promise = new Promise(done => {
    resolve = done;
  });
  return { promise, resolve };
};

describe('ArticleVersionHistoryPanel', () => {
  beforeEach(() => {
    showPaywall.value = false;
    ArticlesAPI.getVersions.mockClear();
    ArticlesAPI.getVersions.mockResolvedValue({ data: { payload: versions } });
  });

  it('ignores a version that finishes loading after the panel is reopened', async () => {
    const slowVersion = deferred();
    ArticlesAPI.getVersion.mockReturnValueOnce(slowVersion.promise);
    const wrapper = mount(ArticleVersionHistoryPanel, {
      props: { article },
      global: { stubs },
    });

    wrapper.vm.open();
    await flushPromises();
    await wrapper.findAll('li button')[1].trigger('click');

    wrapper.vm.open();
    await flushPromises();
    slowVersion.resolve({
      data: { payload: { ...versions[1], content: '14 days' } },
    });
    await flushPromises();

    expect(wrapper.findAll('li')).toHaveLength(2);
    expect(wrapper.text()).not.toContain(
      'HELP_CENTER.EDIT_ARTICLE_PAGE.VERSION_HISTORY.ALL_VERSIONS'
    );
  });

  it('shows what a version changed compared with the version before it', async () => {
    const versionContent = {
      2: { ...versions[0], content: '30 days' },
      1: { ...versions[1], content: '14 days' },
    };
    ArticlesAPI.getVersion.mockImplementation(({ versionId }) =>
      Promise.resolve({ data: { payload: versionContent[versionId] } })
    );
    const wrapper = mount(ArticleVersionHistoryPanel, {
      props: { article },
      global: { stubs },
    });

    wrapper.vm.open();
    await flushPromises();
    await wrapper.findAll('li button')[0].trigger('click');
    await flushPromises();

    expect(
      wrapper.findComponent({ name: 'ArticleDiffContent' }).props()
    ).toEqual({
      fromTitle: 'Refunds',
      fromContent: '14 days',
      toTitle: 'Refund policy',
      toContent: '30 days',
    });
  });

  it('shows the oldest version as entirely added', async () => {
    ArticlesAPI.getVersion.mockClear();
    ArticlesAPI.getVersion.mockResolvedValue({
      data: { payload: { ...versions[1], content: '14 days' } },
    });
    const wrapper = mount(ArticleVersionHistoryPanel, {
      props: { article },
      global: { stubs },
    });

    wrapper.vm.open();
    await flushPromises();
    await wrapper.findAll('li button')[1].trigger('click');
    await flushPromises();

    expect(ArticlesAPI.getVersion).toHaveBeenCalledTimes(1);
    expect(
      wrapper.findComponent({ name: 'ArticleDiffContent' }).props()
    ).toEqual({
      fromTitle: '',
      fromContent: '',
      toTitle: 'Refunds',
      toContent: '14 days',
    });
  });

  it('shows the upgrade prompt without loading versions on plans without version history', async () => {
    showPaywall.value = true;
    const wrapper = mount(ArticleVersionHistoryPanel, {
      props: { article },
      global: { stubs },
    });

    wrapper.vm.open();
    await flushPromises();

    expect(wrapper.find('.version-history-paywall').exists()).toBe(true);
    expect(ArticlesAPI.getVersions).not.toHaveBeenCalled();
    expect(wrapper.findAll('li')).toHaveLength(0);
  });
});
