/* global axios */
import ApiClient from './ApiClient';

class ZbsTemplateDesignsAPI extends ApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  getAll(inboxId) {
    return axios.get(`${this.url}/${inboxId}/zbs_template_designs`);
  }

  presets(inboxId) {
    return axios.get(`${this.url}/${inboxId}/zbs_template_designs/presets`);
  }

  show(inboxId, id) {
    return axios.get(`${this.url}/${inboxId}/zbs_template_designs/${id}`);
  }

  create(inboxId, design) {
    return axios.post(`${this.url}/${inboxId}/zbs_template_designs`, {
      zbs_template_design: design,
    });
  }

  update(inboxId, id, design) {
    return axios.patch(`${this.url}/${inboxId}/zbs_template_designs/${id}`, {
      zbs_template_design: design,
    });
  }

  delete(inboxId, id) {
    return axios.delete(`${this.url}/${inboxId}/zbs_template_designs/${id}`);
  }

  uploadImage(inboxId, file) {
    const formData = new FormData();
    formData.append('file', file);
    return axios.post(
      `${this.url}/${inboxId}/zbs_template_designs/upload_image`,
      formData
    );
  }

  submit(inboxId, id) {
    return axios.post(
      `${this.url}/${inboxId}/zbs_template_designs/${id}/submit`
    );
  }
}

export default new ZbsTemplateDesignsAPI();
