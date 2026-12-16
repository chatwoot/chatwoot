/* global axios */
import ApiClient from '../ApiClient';

class CaptainStripeSettings extends ApiClient {
  constructor() {
    super('captain/stripe_settings', { accountScoped: true });
  }

  get() {
    return axios.get(this.url);
  }

  update(data) {
    return axios.put(this.url, data);
  }

  updateAssistant(assistantId, data) {
    return axios.put(`${this.url}/assistants/${assistantId}`, data);
  }
}

export default new CaptainStripeSettings();
