// Single source of truth for billing currencies on the frontend.
// Adding a currency = one entry in BILLING_CURRENCY_CONFIG, add the code to
// SUPPORTED_BILLING_CURRENCIES, and add its label key under
// BILLING_SETTINGS.CURRENCY.OPTIONS in the locale files.

export const DEFAULT_BILLING_CURRENCY = 'usd';

// Account locale => suggested billing currency; mirrors Enterprise::Billing::Currencies::LOCALE_DEFAULTS.
export const LOCALE_DEFAULT_CURRENCY = { pt_BR: 'brl' };

export const currencyForLocale = locale =>
  LOCALE_DEFAULT_CURRENCY[locale] || DEFAULT_BILLING_CURRENCY;

// Order here drives the order of the currency toggle in the UI.
export const SUPPORTED_BILLING_CURRENCIES = ['usd', 'brl'];

export const BILLING_CURRENCY_CONFIG = {
  usd: {
    code: 'usd',
    intlLocale: 'en-US',
    i18nLabelKey: 'BILLING_SETTINGS.CURRENCY.OPTIONS.USD',
  },
  brl: {
    code: 'brl',
    intlLocale: 'pt-BR',
    i18nLabelKey: 'BILLING_SETTINGS.CURRENCY.OPTIONS.BRL',
  },
};

export const getCurrencyConfig = code =>
  BILLING_CURRENCY_CONFIG[(code || DEFAULT_BILLING_CURRENCY).toLowerCase()] ||
  BILLING_CURRENCY_CONFIG[DEFAULT_BILLING_CURRENCY];

export const formatCurrencyAmount = (amount, code, options = {}) => {
  const { intlLocale, code: currencyCode } = getCurrencyConfig(code);
  return new Intl.NumberFormat(intlLocale, {
    style: 'currency',
    currency: currencyCode.toUpperCase(),
    ...options,
  }).format(amount);
};

// External legal and compliance resources linked from the billing page.
export const LEGAL_COMPLIANCE_LINKS = {
  TRUST_CENTER_URL: 'https://trust.chatwoot.com',
};

// Free trial: the sidebar trial card turns urgent this many days before the trial ends.
export const TRIAL_ENDING_SOON_DAYS = 3;
// Seats an admin can set during a trial; matches Enterprise::Billing::TrialService::MAX_SEATS.
export const TRIAL_MAX_SEATS = 25;

// Free trial: how often the trial countdown re-reads the clock.
export const TRIAL_CLOCK_INTERVAL_MS = 60 * 1000;
