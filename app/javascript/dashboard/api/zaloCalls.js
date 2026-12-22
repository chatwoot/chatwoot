/* global axios */
import ApiClient from './ApiClient';

class ZaloCallsAPI extends ApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  getConsent(inboxId, contactId) {
    return axios.get(`${this.url}/${inboxId}/zalo_calls/consent`, {
      params: { contact_id: contactId },
    });
  }

  requestConsent(inboxId, { contactId, reasonCode, callType }) {
    return axios.post(`${this.url}/${inboxId}/zalo_calls/consent`, {
      contact_id: contactId,
      reason_code: reasonCode,
      call_type: callType,
    });
  }

  getDialString(inboxId, conversationId) {
    return axios.get(`${this.url}/${inboxId}/zalo_calls/dial`, {
      params: { conversation_id: conversationId },
    });
  }

  getCallCenter(inboxId) {
    return axios.get(`${this.url}/${inboxId}/zalo_calls/call_center`);
  }

  createInboundLink(inboxId, { callType, branchId }) {
    return axios.post(`${this.url}/${inboxId}/zalo_calls/inbound_link`, {
      call_type: callType,
      branch_id: branchId,
    });
  }
}

export default new ZaloCallsAPI();
