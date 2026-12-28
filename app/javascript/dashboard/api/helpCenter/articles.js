/* global axios */

import PortalsAPI from './portals';
import { getArticleSearchURL } from 'dashboard/helper/URLHelper.js';

const bulkTargetParams = ({ articleIds, filters }) => {
  if (!filters) return { ids: articleIds };

  const { locale, status, authorId, categorySlug, query } = filters;
  return {
    select_all: true,
    filters: {
      locale,
      status,
      author_id: authorId,
      category_slug: categorySlug,
      query,
    },
  };
};

class ArticlesAPI extends PortalsAPI {
  constructor() {
    super('articles', { accountScoped: true });
  }

  getArticles({
    pageNumber,
    portalSlug,
    locale,
    status,
    authorId,
    categorySlug,
    sort,
    query,
    signal,
  }) {
    const url = getArticleSearchURL({
      pageNumber,
      portalSlug,
      locale,
      status,
      authorId,
      categorySlug,
      sort,
      query,
      host: this.url,
    });

    return axios.get(url, { signal });
  }

  searchArticles({ portalSlug, query, status }) {
    const url = getArticleSearchURL({
      portalSlug,
      query,
      status,
      host: this.url,
    });
    return axios.get(url);
  }

  getArticle({ id, portalSlug }) {
    return axios.get(`${this.url}/${portalSlug}/articles/${id}`);
  }

  getPreviewToken({ id, portalSlug }) {
    return axios.get(`${this.url}/${portalSlug}/articles/${id}/preview_token`);
  }

  getVersions({ portalSlug, articleId }) {
    return axios.get(
      `${this.url}/${portalSlug}/articles/${articleId}/versions`
    );
  }

  getVersion({ portalSlug, articleId, versionId }) {
    return axios.get(
      `${this.url}/${portalSlug}/articles/${articleId}/versions/${versionId}`
    );
  }

  restoreVersion({ portalSlug, articleId, versionId }) {
    return axios.post(
      `${this.url}/${portalSlug}/articles/${articleId}/versions/${versionId}/restore`
    );
  }

  updateArticle({ portalSlug, articleId, articleObj }) {
    return axios.patch(
      `${this.url}/${portalSlug}/articles/${articleId}`,
      articleObj
    );
  }

  createArticle({ portalSlug, articleObj }) {
    const { content, title, authorId, categoryId, locale } = articleObj;
    return axios.post(`${this.url}/${portalSlug}/articles`, {
      content,
      title,
      author_id: authorId,
      category_id: categoryId,
      locale,
    });
  }

  deleteArticle({ articleId, portalSlug }) {
    return axios.delete(`${this.url}/${portalSlug}/articles/${articleId}`);
  }

  reorderArticles({ portalSlug, reorderedGroup, categorySlug }) {
    return axios.post(`${this.url}/${portalSlug}/articles/reorder`, {
      positions_hash: reorderedGroup,
      category_slug: categorySlug,
    });
  }

  bulkTranslate({ portalSlug, articleIds, locale, categoryId, force = false }) {
    return axios.post(
      `${this.url}/${portalSlug}/articles/bulk_actions/translate`,
      { ids: articleIds, locale, category_id: categoryId, force }
    );
  }

  bulkUpdateStatus({ portalSlug, articleIds, filters, status }) {
    return axios.patch(
      `${this.url}/${portalSlug}/articles/bulk_actions/update_status`,
      { ...bulkTargetParams({ articleIds, filters }), status }
    );
  }

  bulkUpdateCategory({ portalSlug, articleIds, filters, categoryId }) {
    return axios.patch(
      `${this.url}/${portalSlug}/articles/bulk_actions/update_category`,
      { ...bulkTargetParams({ articleIds, filters }), category_id: categoryId }
    );
  }

  bulkDelete({ portalSlug, articleIds, filters }) {
    return axios.delete(
      `${this.url}/${portalSlug}/articles/bulk_actions/delete_articles`,
      { data: bulkTargetParams({ articleIds, filters }) }
    );
  }
}

export default new ArticlesAPI();
