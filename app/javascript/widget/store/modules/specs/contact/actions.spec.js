import { API } from 'widget/helpers/axios';
import { sendMessage } from 'widget/helpers/utils';
import { actions } from '../../contacts';

const commit = vi.fn();
const dispatch = vi.fn();

vi.mock('widget/helpers/axios');
vi.mock('widget/helpers/utils', () => ({
  sendMessage: vi.fn(),
}));

describe('#actions', () => {
  describe('#setUser', () => {
    it('sends correct actions if contact object is refreshed ', async () => {
      const user = {
        email: 'thoma@sphadikam.com',
        name: 'Adu Thoma',
        avatar_url: '',
      };
      vi.spyOn(API, 'patch').mockResolvedValue({
        data: { widget_auth_token: 'token' },
      });
      await actions.setUser({ commit, dispatch }, { identifier: 1, user });
      expect(sendMessage.mock.calls).toEqual([
        [{ data: { widgetAuthToken: 'token' }, event: 'setAuthCookie' }],
      ]);
      expect(commit.mock.calls).toEqual([]);
      expect(dispatch.mock.calls).toEqual([
        ['get'],
        ['conversation/clearConversations', {}, { root: true }],
        ['conversation/fetchOldConversations', {}, { root: true }],
        ['conversationAttributes/getAttributes', {}, { root: true }],
      ]);
    });

    it('sends correct actions if identifierHash is passed ', async () => {
      const user = {
        email: 'thoma@sphadikam.com',
        name: 'Adu Thoma',
        avatar_url: '',
        identifier_hash: '12345',
      };
      vi.spyOn(API, 'patch').mockResolvedValue({ data: { id: 1 } });
      await actions.setUser({ commit, dispatch }, { identifier: 1, user });
      expect(sendMessage.mock.calls).toEqual([]);
      expect(commit.mock.calls).toEqual([]);
      expect(dispatch.mock.calls).toEqual([
        ['get'],
        ['conversation/clearConversations', {}, { root: true }],
        ['conversation/fetchOldConversations', {}, { root: true }],
        ['conversationAttributes/getAttributes', {}, { root: true }],
      ]);
    });

    it('does not call sendMessage if contact object is not refreshed ', async () => {
      const user = {
        email: 'thoma@sphadikam.com',
        name: 'Adu Thoma',
        avatar_url: '',
      };
      API.patch.mockResolvedValue({ data: { id: 1 } });
      await actions.setUser({ commit, dispatch }, { identifier: 1, user });
      expect(sendMessage.mock.calls).toEqual([]);
      expect(commit.mock.calls).toEqual([]);
      expect(dispatch.mock.calls).toEqual([['get']]);
    });
  });

  describe('#identify', () => {
    const refreshCalls = [
      ['conversation/clearMessages', {}, { root: true }],
      ['conversation/fetchOldConversations', {}, { root: true }],
      ['conversationAttributes/getAttributes', {}, { root: true }],
    ];

    it('stores the new session token and refreshes when the session moved', async () => {
      API.post.mockResolvedValue({
        data: { id: 2, widget_auth_token: 'new-token' },
      });
      await actions.identify(
        { commit, dispatch },
        { identityToken: 'signed-token' }
      );
      expect(API.post).toHaveBeenCalledWith(
        expect.stringContaining('/api/v1/widget/contact/identify'),
        { identity_token: 'signed-token' }
      );
      expect(sendMessage.mock.calls).toEqual([
        [{ data: { widgetAuthToken: 'new-token' }, event: 'setAuthCookie' }],
      ]);
      expect(dispatch.mock.calls).toEqual([
        ['get'],
        ['conversation/clearConversations', {}, { root: true }],
        ...refreshCalls,
      ]);
    });

    it('refreshes messages and keeps queued metadata when the session token stays the same', async () => {
      API.post.mockResolvedValue({ data: { id: 1 } });
      await actions.identify(
        { commit, dispatch },
        { identityToken: 'signed-token' }
      );
      expect(sendMessage.mock.calls).toEqual([]);
      expect(dispatch.mock.calls).toEqual([['get'], ...refreshCalls]);
    });

    it('sends an identify error to the SDK when the token is refused', async () => {
      API.post.mockRejectedValue({
        response: { status: 401, data: { error: 'Invalid identity token' } },
      });
      await actions.identify(
        { commit, dispatch },
        { identityToken: 'expired-token' }
      );
      expect(sendMessage.mock.calls).toEqual([
        [
          {
            event: 'error',
            errorType: 'IDENTIFY_ERROR',
            data: { error: 'Invalid identity token' },
          },
        ],
      ]);
      expect(dispatch.mock.calls).toEqual([]);
    });
  });

  describe('#update', () => {
    it('sends correct actions', async () => {
      const user = {
        email: 'thoma@sphadikam.com',
        name: 'Adu Thoma',
        avatar_url: '',
        identifier_hash: 'random_hex_identifier_hash',
      };
      API.patch.mockResolvedValue({ data: { id: 1 } });
      await actions.update({ commit, dispatch }, { identifier: 1, user });
      expect(commit.mock.calls).toEqual([]);
      expect(dispatch.mock.calls).toEqual([['get']]);
    });
  });
});
