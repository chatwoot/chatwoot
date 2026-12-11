import { mount } from '@vue/test-utils';
import IdentityValidationDescription from '../components/IdentityValidationDescription.vue';

const isFeatureEnabled = vi.fn();

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ isCloudFeatureEnabled: isFeatureEnabled }),
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

describe('IdentityValidationDescription', () => {
  it('recommends signed tokens when the account has them', () => {
    isFeatureEnabled.mockReturnValue(true);

    expect(mount(IdentityValidationDescription).text()).toBe(
      'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.DESCRIPTION_WITH_SIGNED_TOKEN'
    );
  });

  it('keeps the HMAC description when the account does not have signed tokens', () => {
    isFeatureEnabled.mockReturnValue(false);

    expect(mount(IdentityValidationDescription).text()).toBe(
      'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.DESCRIPTION'
    );
  });
});
