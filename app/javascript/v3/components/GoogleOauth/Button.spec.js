import { shallowMount } from '@vue/test-utils';
import GoogleOAuthButton from './Button.vue';

function getWrapper(props = {}) {
  return shallowMount(GoogleOAuthButton, {
    props,
    mocks: { $t: text => text },
  });
}

describe('GoogleOAuthButton.vue', () => {
  beforeEach(() => {
    const meta = document.createElement('meta');
    meta.setAttribute('name', 'csrf-token');
    meta.setAttribute('content', 'csrf-token-value');
    document.head.appendChild(meta);
  });

  afterEach(() => {
    document.head.querySelector('meta[name="csrf-token"]')?.remove();
  });

  it('posts to the Google sign in request path with the CSRF token', async () => {
    const wrapper = getWrapper();
    await wrapper.vm.$nextTick();
    const form = wrapper.find('form');

    expect(form.attributes('method')).toBe('POST');
    expect(form.attributes('action')).toBe('/omniauth/google_oauth2');
    expect(wrapper.find('input[name="authenticity_token"]').element.value).toBe(
      'csrf-token-value'
    );
    expect(wrapper.find('button[type="submit"]').exists()).toBe(true);
    expect(wrapper.find('input[name="redirect_url"]').exists()).toBe(false);
    expect(wrapper.find('input[name="sso_account_id"]').exists()).toBe(false);
    expect(wrapper.find('input[name="state"]').exists()).toBe(false);
  });

  it('sends the redirect url with the sign in request', () => {
    const redirectUrl =
      'settings/billing?plan_handle=growth&shop=store.myshopify.com';
    const wrapper = getWrapper({ redirectUrl });

    expect(wrapper.find('input[name="redirect_url"]').element.value).toBe(
      redirectUrl
    );
  });

  it('sends the SSO account id with the sign in request', () => {
    const redirectUrl = `settings/integrations/shopify?shopify_pending_install=${'a'.repeat(32)}`;
    const wrapper = getWrapper({ redirectUrl, ssoAccountId: '42' });

    expect(wrapper.find('input[name="redirect_url"]').element.value).toBe(
      redirectUrl
    );
    expect(wrapper.find('input[name="sso_account_id"]').element.value).toBe(
      '42'
    );
  });
});
