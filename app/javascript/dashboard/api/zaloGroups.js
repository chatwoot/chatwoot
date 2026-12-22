/* global axios */
import ApiClient from './ApiClient';

class ZaloGroupsAPI extends ApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  getAll(inboxId) {
    return axios.get(`${this.url}/${inboxId}/zalo_groups`);
  }

  quota(inboxId) {
    return axios.get(`${this.url}/${inboxId}/zalo_groups/quota`);
  }

  candidates(inboxId, query) {
    return axios.get(`${this.url}/${inboxId}/zalo_groups/candidates`, {
      params: { q: query },
    });
  }

  create(inboxId, group) {
    return axios.post(`${this.url}/${inboxId}/zalo_groups`, group);
  }
}

export default new ZaloGroupsAPI();
