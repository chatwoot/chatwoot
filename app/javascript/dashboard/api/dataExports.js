/* global axios */
import ApiClient from './ApiClient';

class DataExportsAPI extends ApiClient {
  constructor() {
    super('data_exports', { accountScoped: true });
  }

  get({ beforeId, status, signal } = {}) {
    return axios.get(this.url, {
      params: { before_id: beforeId, status },
      signal,
    });
  }

  download(id) {
    return axios.get(`${this.url}/${id}/download`);
  }

  preview(selection, signal) {
    return axios.post(`${this.url}/preview`, selection, { signal });
  }

  retry(id) {
    return axios.post(`${this.url}/${id}/retry`);
  }

  rerun(id) {
    return axios.post(`${this.url}/${id}/rerun`);
  }
}

export default new DataExportsAPI();
