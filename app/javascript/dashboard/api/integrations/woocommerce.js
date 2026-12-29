/* global axios */
import ApiClient from '../ApiClient';

class WooCommerceAPI extends ApiClient {
  constructor() {
    super('integrations/woocommerce', { accountScoped: true });
  }

  getStores() {
    return axios.get(`${this.url}/stores`);
  }

  createStore(store) {
    return axios.post(`${this.url}/stores`, { store });
  }

  updateStore(id, store) {
    return axios.patch(`${this.url}/stores/${id}`, { store });
  }

  deleteStore(id) {
    return axios.delete(`${this.url}/stores/${id}`);
  }

  getOrders(contactId, signal) {
    return axios.get(`${this.url}/orders`, {
      params: { contact_id: contactId },
      signal,
    });
  }
}

export default new WooCommerceAPI();
