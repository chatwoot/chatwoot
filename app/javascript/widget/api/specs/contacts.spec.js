import { API } from 'widget/helpers/axios';
import ContactsAPI from '../contacts';

vi.mock('widget/helpers/axios');

describe('#identify', () => {
  it('posts the identity token to the identify endpoint', () => {
    vi.spyOn(window, 'location', 'get').mockReturnValue({
      ...window.location,
      search: '?website_token=abc',
    });

    ContactsAPI.identify('signed-token');

    expect(API.post).toHaveBeenCalledWith(
      '/api/v1/widget/contact/identify?website_token=abc',
      { identity_token: 'signed-token' }
    );
  });
});
