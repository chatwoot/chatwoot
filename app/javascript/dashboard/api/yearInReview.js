/* global axios */
import ApiClient from './ApiClient';

class YearInReviewAPI extends ApiClient {
  constructor() {
    super('year_in_review', { accountScoped: true, apiVersion: 'v2' });
  }

  get() {
    return axios.get(this.url);
  }
}

export default new YearInReviewAPI();
