import axios from 'axios';
import { uploadExternalImage, uploadFile } from 'dashboard/helper/uploadHelper';
import * as types from '../../../mutation-types';
import { actions } from '../actions';

vi.mock('dashboard/helper/uploadHelper');

const articleList = [
  {
    id: 1,
    category_id: 1,
    title: 'Documents are required to complete KYC',
  },
];

const camelCasedArticle = {
  id: 1,
  categoryId: 1,
  title: 'Documents are required to complete KYC',
};

const commit = vi.fn();
const dispatch = vi.fn();
global.axios = axios;
vi.mock('axios');

describe('#actions', () => {
  describe('#index', () => {
    it('sends correct actions if API is success', async () => {
      axios.get.mockResolvedValue({
        data: {
          payload: articleList,
          meta: {
            current_page: '1',
            articles_count: 5,
          },
        },
      });
      await actions.index(
        { commit },
        { pageNumber: 1, portalSlug: 'test', locale: 'en' }
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_UI_FLAG, { isFetching: true }],
        [types.default.CLEAR_ARTICLES],
        [
          types.default.ADD_MANY_ARTICLES,
          [
            {
              id: 1,
              categoryId: 1,
              title: 'Documents are required to complete KYC',
            },
          ],
        ],
        [
          types.default.SET_ARTICLES_META,
          { currentPage: '1', articlesCount: 5 },
        ],
        [types.default.ADD_MANY_ARTICLES_ID, [1]],
        [types.default.SET_UI_FLAG, { isFetching: false }],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.get.mockRejectedValue({ message: 'Incorrect header' });
      await expect(
        actions.index(
          { commit },
          { pageNumber: 1, portalSlug: 'test', locale: 'en' }
        )
      ).rejects.toThrow(Error);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_UI_FLAG, { isFetching: true }],
        [types.default.SET_UI_FLAG, { isFetching: false }],
      ]);
    });
  });

  describe('#create', () => {
    it('sends correct actions if API is success', async () => {
      axios.post.mockResolvedValue({ data: { payload: camelCasedArticle } });
      await actions.create({ commit, dispatch }, camelCasedArticle);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_UI_FLAG, { isCreating: true }],
        [types.default.ADD_ARTICLE, camelCasedArticle],
        [types.default.ADD_ARTICLE_ID, 1],
        [types.default.ADD_ARTICLE_FLAG, 1],
        [types.default.SET_UI_FLAG, { isCreating: false }],
      ]);
    });

    it('sends correct actions if API is error', async () => {
      axios.post.mockRejectedValue({ message: 'Incorrect header' });
      await expect(actions.create({ commit }, articleList[0])).rejects.toThrow(
        Error
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_UI_FLAG, { isCreating: true }],
        [types.default.SET_UI_FLAG, { isCreating: false }],
      ]);
    });
  });

  describe('#update', () => {
    it('sends correct actions if API is success', async () => {
      axios.patch.mockResolvedValue({ data: { payload: camelCasedArticle } });
      await actions.update(
        { commit },
        {
          portalSlug: 'room-rental',
          articleId: 1,
          title: 'Documents are required to complete KYC',
        }
      );
      expect(commit.mock.calls).toEqual([
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: true }, articleId: 1 },
        ],
        [types.default.UPDATE_ARTICLE, camelCasedArticle],
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: false }, articleId: 1 },
        ],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.patch.mockRejectedValue({ message: 'Incorrect header' });
      await expect(
        actions.update(
          { commit },
          {
            portalSlug: 'room-rental',
            articleId: 1,
            title: 'Documents are required to complete KYC',
          }
        )
      ).rejects.toThrow(Error);

      expect(commit.mock.calls).toEqual([
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: true }, articleId: 1 },
        ],
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: false }, articleId: 1 },
        ],
      ]);
    });
  });

  describe('#publishDraft', () => {
    const state = {
      articles: {
        byId: {
          1: {
            id: 1,
            draftTitle: 'Draft title',
            draftContent: 'Draft content',
          },
        },
      },
    };

    it('dispatches update promoting the edited fields and clearing the draft', async () => {
      await actions.publishDraft(
        { dispatch, state },
        { portalSlug: 'room-rental', articleId: 1 }
      );
      expect(dispatch).toHaveBeenCalledWith('update', {
        portalSlug: 'room-rental',
        articleId: 1,
        status: undefined,
        draft_title: null,
        draft_content: null,
        title: 'Draft title',
        content: 'Draft content',
      });
    });

    it('only sends the fields that were actually edited', async () => {
      const partialState = {
        articles: { byId: { 1: { id: 1, draftContent: 'Only content' } } },
      };
      await actions.publishDraft(
        { dispatch, state: partialState },
        { portalSlug: 'room-rental', articleId: 1 }
      );
      expect(dispatch).toHaveBeenCalledWith('update', {
        portalSlug: 'room-rental',
        articleId: 1,
        status: undefined,
        draft_title: null,
        draft_content: null,
        content: 'Only content',
      });
    });

    it('forwards a status to change it in the same update', async () => {
      await actions.publishDraft(
        { dispatch, state },
        { portalSlug: 'room-rental', articleId: 1, status: 'archived' }
      );
      expect(dispatch).toHaveBeenCalledWith(
        'update',
        expect.objectContaining({
          status: 'archived',
          title: 'Draft title',
          content: 'Draft content',
          draft_title: null,
          draft_content: null,
        })
      );
    });
  });

  describe('#discardDraft', () => {
    it('dispatches update clearing the draft columns', async () => {
      await actions.discardDraft(
        { dispatch },
        { portalSlug: 'room-rental', articleId: 1 }
      );
      expect(dispatch).toHaveBeenCalledWith('update', {
        portalSlug: 'room-rental',
        articleId: 1,
        status: undefined,
        draft_title: null,
        draft_content: null,
      });
    });

    it('forwards a status to change it in the same update', async () => {
      await actions.discardDraft(
        { dispatch },
        { portalSlug: 'room-rental', articleId: 1, status: 'draft' }
      );
      expect(dispatch).toHaveBeenCalledWith('update', {
        portalSlug: 'room-rental',
        articleId: 1,
        status: 'draft',
        draft_title: null,
        draft_content: null,
      });
    });
  });

  describe('#restoreVersion', () => {
    it('commits the article returned by the API', async () => {
      axios.post.mockResolvedValue({
        data: { payload: { id: 1, draft_content: '30 days' } },
      });
      const articleId = await actions.restoreVersion(
        { commit },
        { portalSlug: 'room-rental', articleId: 1, versionId: 5 }
      );
      expect(articleId).toBe(1);
      expect(axios.post).toHaveBeenCalledWith(
        '/api/v1/portals/room-rental/articles/1/versions/5/restore'
      );
      expect(commit.mock.calls).toEqual([
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: true }, articleId: 1 },
        ],
        [types.default.UPDATE_ARTICLE, { id: 1, draftContent: '30 days' }],
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: false }, articleId: 1 },
        ],
      ]);
    });

    it('throws and clears the updating flag if the API fails', async () => {
      axios.post.mockRejectedValue({ message: 'Not found' });
      await expect(
        actions.restoreVersion(
          { commit },
          { portalSlug: 'room-rental', articleId: 1, versionId: 5 }
        )
      ).rejects.toThrow(Error);
      expect(commit.mock.calls).toEqual([
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: true }, articleId: 1 },
        ],
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isUpdating: false }, articleId: 1 },
        ],
      ]);
    });
  });

  describe('#delete', () => {
    it('sends correct actions if API is success', async () => {
      axios.delete.mockResolvedValue({ data: articleList[0] });
      await actions.delete(
        { commit },
        { portalSlug: 'test', articleId: articleList[0].id }
      );

      expect(commit.mock.calls).toEqual([
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isDeleting: true }, articleId: 1 },
        ],
        [types.default.REMOVE_ARTICLE, articleList[0].id],
        [types.default.REMOVE_ARTICLE_ID, articleList[0].id],
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isDeleting: false }, articleId: 1 },
        ],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.delete.mockRejectedValue({ message: 'Incorrect header' });
      await expect(
        actions.delete(
          { commit },
          { portalSlug: 'test', articleId: articleList[0].id }
        )
      ).rejects.toThrow(Error);
      expect(commit.mock.calls).toEqual([
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isDeleting: true }, articleId: 1 },
        ],
        [
          types.default.UPDATE_ARTICLE_FLAG,
          { uiFlags: { isDeleting: false }, articleId: 1 },
        ],
      ]);
    });
  });

  describe('attachImage', () => {
    it('should upload the file and return the fileUrl', async () => {
      const mockFile = new Blob(['test'], { type: 'image/png' });
      mockFile.name = 'test.png';
      const onProgress = () => {};
      const signal = new AbortController().signal;

      const mockFileUrl = 'https://test.com/test.png';
      uploadFile.mockResolvedValueOnce({ fileUrl: mockFileUrl });

      const result = await actions.attachImage(
        {},
        { file: mockFile, onProgress, signal }
      );

      expect(uploadFile).toHaveBeenCalledWith(
        mockFile,
        undefined,
        onProgress,
        signal
      );
      expect(result).toBe(mockFileUrl);
    });

    it('should throw an error if the upload fails', async () => {
      const mockFile = new Blob(['test'], { type: 'image/png' });
      mockFile.name = 'test.png';

      const mockError = new Error('Upload failed');
      uploadFile.mockRejectedValueOnce(mockError);

      await expect(actions.attachImage({}, { file: mockFile })).rejects.toThrow(
        'Upload failed'
      );
    });
  });

  describe('uploadExternalImage', () => {
    it('should upload the image from external URL and return the fileUrl', async () => {
      const mockUrl = 'https://example.com/image.jpg';
      const signal = new AbortController().signal;
      const mockFileUrl = 'https://uploaded.example.com/image.jpg';
      uploadExternalImage.mockResolvedValueOnce({ fileUrl: mockFileUrl });

      // When
      const result = await actions.uploadExternalImage(
        {},
        { url: mockUrl, signal }
      );

      // Then
      expect(uploadExternalImage).toHaveBeenCalledWith(
        mockUrl,
        undefined,
        signal
      );
      expect(result).toBe(mockFileUrl);
    });

    it('should throw an error if the upload fails', async () => {
      const mockUrl = 'https://example.com/image.jpg';
      const mockError = new Error('Upload failed');
      uploadExternalImage.mockRejectedValueOnce(mockError);

      await expect(
        actions.uploadExternalImage({}, { url: mockUrl })
      ).rejects.toThrow('Upload failed');
    });
  });

  describe('#reorder', () => {
    const state = {
      articles: {
        byId: {
          1: { id: 1, title: 'Article 1', position: 10 },
          2: { id: 2, title: 'Article 2', position: 20 },
          3: { id: 3, title: 'Article 3', position: 30 },
        },
      },
    };

    it('commits SET_ARTICLE_POSITIONS and calls API when reorder is successful', async () => {
      axios.post.mockResolvedValue({ data: {} });
      const reorderedGroup = { 1: 1, 2: 2, 3: 3 };

      await actions.reorder(
        { commit, state },
        {
          portalSlug: 'test-portal',
          categorySlug: 'test-category',
          reorderedGroup,
        }
      );

      expect(commit).toHaveBeenCalledWith(
        types.default.SET_ARTICLE_POSITIONS,
        reorderedGroup
      );
      expect(axios.post).toHaveBeenCalledWith(
        expect.stringContaining('/portals/test-portal/articles/reorder'),
        { positions_hash: reorderedGroup, category_slug: 'test-category' }
      );
    });

    it('adopts the backend re-spaced positions when the response returns them', async () => {
      const serverPositions = { 1: 10, 2: 30, 3: 20 };
      axios.post.mockResolvedValue({ data: { positions: serverPositions } });

      await actions.reorder(
        { commit, state },
        {
          portalSlug: 'test-portal',
          categorySlug: 'test-category',
          reorderedGroup: { 3: 25 },
        }
      );

      expect(commit).toHaveBeenCalledWith(
        types.default.SET_ARTICLE_POSITIONS,
        serverPositions
      );
    });

    it('rolls back positions and throws when API call fails', async () => {
      axios.post.mockRejectedValue({ message: 'Network error' });
      const reorderedGroup = { 1: 1, 2: 2 };

      await expect(
        actions.reorder(
          { commit, state },
          {
            portalSlug: 'test-portal',
            reorderedGroup,
          }
        )
      ).rejects.toEqual({ message: 'Network error' });

      expect(commit).toHaveBeenCalledWith(
        types.default.SET_ARTICLE_POSITIONS,
        reorderedGroup
      );
      expect(commit).toHaveBeenCalledWith(types.default.SET_ARTICLE_POSITIONS, {
        1: 10,
        2: 20,
      });
    });
  });
});
