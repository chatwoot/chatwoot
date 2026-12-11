import types from '../../../mutation-types';
import { mutations } from '../../contactNotes';
import allNotes from './fixtures';

describe('#mutations', () => {
  describe('#SET_CONTACT_NOTES', () => {
    it('set allNotes records', () => {
      const state = { records: {} };
      mutations[types.SET_CONTACT_NOTES](state, {
        data: allNotes,
        contactId: 1,
      });
      expect(state.records).toEqual({ 1: allNotes });
    });
  });

  describe('#APPEND_CONTACT_NOTES', () => {
    it('adds the next page after the loaded notes, without duplicates', () => {
      const state = { records: { 1: [allNotes[0]] } };
      mutations[types.APPEND_CONTACT_NOTES](state, {
        data: [allNotes[0], allNotes[1]],
        contactId: 1,
      });
      expect(state.records[1]).toEqual([allNotes[0], allNotes[1]]);
    });
  });

  describe('#SET_CONTACT_NOTES_META', () => {
    it('stores the pagination meta for the contact', () => {
      const state = { meta: {} };
      mutations[types.SET_CONTACT_NOTES_META](state, {
        meta: { total_count: 30, page: 2, total_pages: 2 },
        contactId: 1,
      });
      expect(state.meta).toEqual({
        1: { totalCount: 30, page: 2, totalPages: 2 },
      });
    });
  });

  describe('#ADD_CONTACT_NOTE', () => {
    it('push newly created note to the store', () => {
      const state = { records: { 1: [allNotes[0]] } };
      mutations[types.ADD_CONTACT_NOTE](state, {
        data: allNotes[1],
        contactId: 1,
      });
      expect(state.records[1]).toEqual([allNotes[0], allNotes[1]]);
    });
  });
  describe('#DELETE_CONTACT_NOTE', () => {
    it('Delete existing note from records', () => {
      const state = { records: { 1: [{ id: 2 }] } };
      mutations[types.DELETE_CONTACT_NOTE](state, {
        noteId: 2,
        contactId: 1,
      });
      expect(state.records[1]).toEqual([]);
    });
  });
});
