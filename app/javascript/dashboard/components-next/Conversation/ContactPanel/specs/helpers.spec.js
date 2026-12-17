import {
  orderBySaved,
  withHiddenStaticKeys,
  contactLocation,
  contactSocialProfiles,
  whatsappHandle,
  reorderWithinSlots,
} from '../helpers';

describe('orderBySaved', () => {
  it('follows the saved order and appends items that were never arranged', () => {
    expect(orderBySaved(['a', 'b', 'c', 'd'], ['c', 'a'])).toEqual([
      'c',
      'a',
      'b',
      'd',
    ]);
  });

  it('keeps the default order without a saved one', () => {
    expect(orderBySaved(['a', 'b'])).toEqual(['a', 'b']);
  });

  it('orders objects through the key accessor', () => {
    const items = [{ key: 'x' }, { key: 'y' }];
    expect(orderBySaved(items, ['y'], item => item.key)).toEqual([
      { key: 'y' },
      { key: 'x' },
    ]);
  });
});

describe('withHiddenStaticKeys', () => {
  it('keeps a hidden static row before the next visible key it preceded', () => {
    expect(
      withHiddenStaticKeys(
        ['static-referer', 'plan', 'static-browser', 'tier'],
        ['tier', 'plan']
      )
    ).toEqual(['static-browser', 'tier', 'static-referer', 'plan']);
  });

  it('appends a hidden static row that had nothing visible after it', () => {
    expect(
      withHiddenStaticKeys(['plan', 'static-ip-address'], ['plan'])
    ).toEqual(['plan', 'static-ip-address']);
  });
});

describe('contactLocation', () => {
  it('joins city and country and keeps a valid country code', () => {
    expect(
      contactLocation({
        city: 'Istanbul',
        country: 'Türkiye',
        country_code: 'TR',
      })
    ).toEqual({ text: 'Istanbul, Türkiye', countryCode: 'TR' });
  });

  it('drops an invalid country code', () => {
    expect(
      contactLocation({ country: 'Türkiye', country_code: 'TUR' })
    ).toEqual({ text: 'Türkiye', countryCode: '' });
  });

  it('falls back to the free-form location', () => {
    expect(contactLocation({ location: 'Somewhere' })).toEqual({
      text: 'Somewhere',
      countryCode: '',
    });
  });
});

describe('contactSocialProfiles', () => {
  it('prefers social_profiles over the legacy handle fields', () => {
    expect(
      contactSocialProfiles({
        social_profiles: { twitter: 'new', github: 'gh' },
        screen_name: 'old',
        social_telegram_user_name: 'tg',
      })
    ).toEqual({ twitter: 'new', github: 'gh', telegram: 'tg' });
  });
});

describe('whatsappHandle', () => {
  it('strips the leading @ from either source', () => {
    expect(whatsappHandle({ social_profiles: { whatsapp: '@me' } })).toBe('me');
    expect(whatsappHandle({ social_whatsapp_user_name: 'me' })).toBe('me');
    expect(whatsappHandle({})).toBe('');
  });
});

describe('reorderWithinSlots', () => {
  it('rewrites the shown sections in their new order and leaves hidden slots in place', () => {
    const savedOrder = [
      { name: 'conversation_actions' },
      { name: 'contact_notes' },
      { name: 'macros' },
      { name: 'shared_files' },
      { name: 'contact_attributes' },
    ];

    expect(
      reorderWithinSlots(savedOrder, [
        'shared_files',
        'contact_attributes',
        'contact_notes',
      ])
    ).toEqual([
      { name: 'conversation_actions' },
      { name: 'shared_files' },
      { name: 'macros' },
      { name: 'contact_attributes' },
      { name: 'contact_notes' },
    ]);
  });
});
