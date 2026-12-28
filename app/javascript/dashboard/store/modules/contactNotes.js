import types from '../mutation-types';
import ContactNotesAPI from '../../api/contactNotes';
import camelcaseKeys from 'camelcase-keys';

export const state = {
  records: {},
  meta: {},
  uiFlags: {
    isFetching: false,
    isFetchingMore: false,
    isCreating: false,
    isDeleting: false,
  },
};

const sortLatestFirst = notes =>
  [...notes].sort(
    (note1, note2) => note2.created_at - note1.created_at || note2.id - note1.id
  );

export const getters = {
  getAllNotesByContact: _state => contactId => {
    return sortLatestFirst(_state.records[contactId] || []);
  },
  getUIFlags(_state) {
    return _state.uiFlags;
  },
  getMetaByContactId: _state => contactId => {
    return _state.meta[contactId] || {};
  },
  getAllNotesByContactId: _state => contactId => {
    return camelcaseKeys(sortLatestFirst(_state.records[contactId] || []));
  },
};

export const actions = {
  async get({ commit }, { contactId, page = 1 }) {
    const isFirstPage = page === 1;
    const fetchingFlag = isFirstPage ? 'isFetching' : 'isFetchingMore';
    commit(types.SET_CONTACT_NOTES_UI_FLAG, { [fetchingFlag]: true });
    try {
      const {
        data: { payload, meta },
      } = await ContactNotesAPI.get(contactId, page);
      commit(
        isFirstPage ? types.SET_CONTACT_NOTES : types.APPEND_CONTACT_NOTES,
        { contactId, data: payload }
      );
      commit(types.SET_CONTACT_NOTES_META, { contactId, meta });
    } catch (error) {
      throw new Error(error);
    } finally {
      commit(types.SET_CONTACT_NOTES_UI_FLAG, { [fetchingFlag]: false });
    }
  },

  async create({ commit }, { contactId, content }) {
    commit(types.SET_CONTACT_NOTES_UI_FLAG, { isCreating: true });
    try {
      const { data } = await ContactNotesAPI.create(contactId, content);
      commit(types.ADD_CONTACT_NOTE, { contactId, data });
    } catch (error) {
      throw new Error(error);
    } finally {
      commit(types.SET_CONTACT_NOTES_UI_FLAG, { isCreating: false });
    }
  },

  async delete({ commit, state: _state }, { noteId, contactId }) {
    commit(types.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: true });
    try {
      await ContactNotesAPI.delete(contactId, noteId);
      commit(types.DELETE_CONTACT_NOTE, { contactId, noteId });

      const { page, totalPages } = _state.meta[contactId] || {};
      if (page < totalPages) {
        const {
          data: { payload, meta },
        } = await ContactNotesAPI.get(contactId, page);
        commit(types.APPEND_CONTACT_NOTES, { contactId, data: payload });
        commit(types.SET_CONTACT_NOTES_META, { contactId, meta });
      }
    } catch (error) {
      throw new Error(error);
    } finally {
      commit(types.SET_CONTACT_NOTES_UI_FLAG, { isDeleting: false });
    }
  },
};

export const mutations = {
  [types.SET_CONTACT_NOTES_UI_FLAG](_state, data) {
    _state.uiFlags = {
      ..._state.uiFlags,
      ...data,
    };
  },

  [types.SET_CONTACT_NOTES]($state, { data, contactId }) {
    $state.records = {
      ...$state.records,
      [contactId]: data,
    };
  },
  [types.APPEND_CONTACT_NOTES]($state, { data, contactId }) {
    const contactNotes = $state.records[contactId] || [];
    const loadedIds = new Set(contactNotes.map(note => note.id));
    const newNotes = data.filter(note => !loadedIds.has(note.id));
    $state.records[contactId] = [...contactNotes, ...newNotes];
  },
  [types.SET_CONTACT_NOTES_META]($state, { meta, contactId }) {
    $state.meta = {
      ...$state.meta,
      [contactId]: camelcaseKeys(meta),
    };
  },
  [types.ADD_CONTACT_NOTE]($state, { data, contactId }) {
    const contactNotes = $state.records[contactId] || [];
    $state.records[contactId] = [...contactNotes, data];
  },
  [types.DELETE_CONTACT_NOTE]($state, { noteId, contactId }) {
    const contactNotes = $state.records[contactId];
    const withoutDeletedNote = contactNotes.filter(note => note.id !== noteId);
    $state.records[contactId] = [...withoutDeletedNote];
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
