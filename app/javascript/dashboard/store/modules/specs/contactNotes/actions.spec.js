import axios from 'axios';
import { actions } from '../../contactNotes';
import * as types from '../../../mutation-types';
import notesData from './fixtures';

const commit = vi.fn();
global.axios = axios;
vi.mock('axios');

describe('#actions', () => {
  describe('#get', () => {
    it('sends correct actions if API is success', async () => {
      const meta = { total_count: 30, page: 1 };
      axios.get.mockResolvedValue({ data: { payload: notesData, meta } });
      await actions.get({ commit }, { contactId: 23 });
      expect(axios.get).toHaveBeenCalledWith(
        expect.stringContaining('/contacts/23/notes'),
        { params: { page: 1 } }
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isFetching: true }],
        [types.default.SET_CONTACT_NOTES, { contactId: 23, data: notesData }],
        [types.default.SET_CONTACT_NOTES_META, { contactId: 23, meta }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isFetching: false }],
      ]);
    });
    it('appends the notes when it fetches a later page', async () => {
      const meta = { total_count: 30, page: 2 };
      axios.get.mockResolvedValue({ data: { payload: notesData, meta } });
      await actions.get({ commit }, { contactId: 23, page: 2 });
      expect(axios.get).toHaveBeenCalledWith(
        expect.stringContaining('/contacts/23/notes'),
        { params: { page: 2 } }
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isFetchingMore: true }],
        [
          types.default.APPEND_CONTACT_NOTES,
          { contactId: 23, data: notesData },
        ],
        [types.default.SET_CONTACT_NOTES_META, { contactId: 23, meta }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isFetchingMore: false }],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.get.mockRejectedValue({ message: 'Incorrect header' });
      await expect(actions.get({ commit }, { contactId: 23 })).rejects.toThrow(
        Error
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isFetching: true }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isFetching: false }],
      ]);
    });
  });
  describe('#create', () => {
    it('sends correct actions if API is success', async () => {
      axios.post.mockResolvedValue({ data: { id: 2, content: 'hi' } });
      await actions.create({ commit }, { contactId: 1, content: 'hi' });
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isCreating: true }],
        [
          types.default.ADD_CONTACT_NOTE,
          { contactId: 1, data: { id: 2, content: 'hi' } },
        ],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isCreating: false }],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.post.mockRejectedValue({ message: 'Incorrect header' });
      await expect(
        actions.create({ commit }, { contactId: 1, content: 'hi' })
      ).rejects.toThrow(Error);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isCreating: true }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isCreating: false }],
      ]);
    });
  });

  describe('#delete', () => {
    it('sends correct actions if API is success', async () => {
      axios.delete.mockResolvedValue({ data: notesData[0] });
      const state = { meta: { 1: { page: 2, totalPages: 2 } } };
      await actions.delete({ commit, state }, { contactId: 1, noteId: 2 });
      expect(axios.get).not.toHaveBeenCalled();
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: true }],
        [types.default.DELETE_CONTACT_NOTE, { contactId: 1, noteId: 2 }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: false }],
      ]);
    });
    it('fetches the last loaded page again when more pages remain', async () => {
      const meta = { total_count: 20, page: 1, total_pages: 1 };
      axios.delete.mockResolvedValue({ data: notesData[0] });
      axios.get.mockResolvedValue({ data: { payload: notesData, meta } });
      const state = { meta: { 1: { page: 1, totalPages: 2 } } };
      await actions.delete({ commit, state }, { contactId: 1, noteId: 2 });
      expect(axios.get).toHaveBeenCalledWith(
        expect.stringContaining('/contacts/1/notes'),
        { params: { page: 1 } }
      );
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: true }],
        [types.default.DELETE_CONTACT_NOTE, { contactId: 1, noteId: 2 }],
        [types.default.APPEND_CONTACT_NOTES, { contactId: 1, data: notesData }],
        [types.default.SET_CONTACT_NOTES_META, { contactId: 1, meta }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: false }],
      ]);
    });
    it('sends correct actions if API is error', async () => {
      axios.delete.mockRejectedValue({ message: 'Incorrect header' });
      await expect(
        actions.delete(
          { commit, state: { meta: {} } },
          { contactId: 1, noteId: 2 }
        )
      ).rejects.toThrow(Error);
      expect(commit.mock.calls).toEqual([
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: true }],
        [types.default.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: false }],
      ]);
    });
  });
});
