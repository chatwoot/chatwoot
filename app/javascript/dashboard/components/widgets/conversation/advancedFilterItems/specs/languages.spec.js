import { getLanguageName, getLanguageDirection } from '../languages';

describe('#getLanguageName', () => {
  it('Returns correct language name', () => {
    expect(getLanguageName('es')).toEqual('Spanish');
    expect(getLanguageName()).toEqual('');
    expect(getLanguageName('rrr')).toEqual('');
    expect(getLanguageName('')).toEqual('');
  });
});

describe('#getLanguageDirection', () => {
  it('Returns correct language direction', () => {
    expect(getLanguageDirection('es')).toEqual(false);
    expect(getLanguageDirection('ar')).toEqual(true);
    expect(getLanguageDirection('as')).toEqual(false);
  });

  it('ignores the region', () => {
    expect(getLanguageDirection('ur_IN')).toEqual(true);
    expect(getLanguageDirection('fa-IR')).toEqual(true);
    expect(getLanguageDirection('pt_BR')).toEqual(false);
  });
});
