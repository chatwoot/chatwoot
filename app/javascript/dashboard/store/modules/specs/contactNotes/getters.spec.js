import { getters } from '../../contactNotes';
import notesData from './fixtures';

describe('#getters', () => {
  it('getAllNotesByContact', () => {
    const state = { records: { 1: notesData } };
    expect(getters.getAllNotesByContact(state)(1)).toEqual(notesData);
  });

  it('getAllNotesByContactId lists notes newest first, the order the API pages them', () => {
    const state = {
      records: {
        1: [
          { id: 2, content: 'older', created_at: 1000 },
          { id: 1, content: 'newer', created_at: 2000 },
        ],
      },
    };
    expect(
      getters
        .getAllNotesByContactId(state)(1)
        .map(note => note.content)
    ).toEqual(['newer', 'older']);
  });

  it('getMetaByContactId', () => {
    const state = { meta: { 1: { totalCount: 30, page: 2 } } };
    expect(getters.getMetaByContactId(state)(1)).toEqual({
      totalCount: 30,
      page: 2,
    });
    expect(getters.getMetaByContactId(state)(2)).toEqual({});
  });

  it('getUIFlags', () => {
    const state = {
      uiFlags: {
        isFetching: true,
        isCreating: false,
        isDeleting: false,
      },
    };
    expect(getters.getUIFlags(state)).toEqual({
      isFetching: true,
      isCreating: false,
      isDeleting: false,
    });
  });
});
