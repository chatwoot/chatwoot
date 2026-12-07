import { mount } from '@vue/test-utils';

import LegalComplianceCard from '../components/LegalComplianceCard.vue';

const DPA_SIGNING_URL = 'https://app.hellosign.com/s/example';

vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({
    replaceInstallationName: text => text.replace(/chatwoot/gi, 'Acme'),
  }),
}));

const translations = {
  'BILLING_SETTINGS.LEGAL_COMPLIANCE.TITLE': 'Legal & Compliance',
  'BILLING_SETTINGS.LEGAL_COMPLIANCE.DPA.DESCRIPTION':
    'Sign a Data Processing Agreement between your organization and Chatwoot.',
  'BILLING_SETTINGS.LEGAL_COMPLIANCE.DPA.BUTTON_TXT': 'Sign DPA',
  'BILLING_SETTINGS.LEGAL_COMPLIANCE.TRUST_CENTER.BUTTON_TXT': 'Trust Center',
};

const mountComponent = (props = { dpaSigningUrl: DPA_SIGNING_URL }) =>
  mount(LegalComplianceCard, {
    props,
    global: {
      mocks: {
        $t: key => translations[key] || key,
      },
    },
  });

const findButton = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

describe('LegalComplianceCard', () => {
  beforeEach(() => {
    vi.spyOn(window, 'open').mockImplementation(() => null);
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('uses the installation name in the DPA description', () => {
    const wrapper = mountComponent();

    expect(wrapper.text()).toContain('Legal & Compliance');
    expect(wrapper.text()).toContain(
      'Sign a Data Processing Agreement between your organization and Acme.'
    );
  });

  it('opens the DPA signing link in a new tab', async () => {
    const wrapper = mountComponent();

    await findButton(wrapper, 'Sign DPA').trigger('click');

    expect(window.open).toHaveBeenCalledWith(
      DPA_SIGNING_URL,
      '_blank',
      'noopener,noreferrer'
    );
  });

  it('hides the DPA row when no signing link is configured', () => {
    const wrapper = mountComponent({ dpaSigningUrl: '' });

    expect(findButton(wrapper, 'Sign DPA')).toBeUndefined();
    expect(findButton(wrapper, 'Trust Center')).toBeDefined();
  });

  it('opens the Trust Center in a new tab', async () => {
    const wrapper = mountComponent();

    await findButton(wrapper, 'Trust Center').trigger('click');

    expect(window.open).toHaveBeenCalledWith(
      'https://trust.chatwoot.com',
      '_blank',
      'noopener,noreferrer'
    );
  });
});
