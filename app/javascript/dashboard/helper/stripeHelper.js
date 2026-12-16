// Stripe API units are independent of the locale's display precision.
const ZERO_DECIMAL_CURRENCIES = [
  'BIF',
  'CLP',
  'DJF',
  'GNF',
  'JPY',
  'KMF',
  'KRW',
  'MGA',
  'PYG',
  'RWF',
  'VND',
  'VUV',
  'XAF',
  'XOF',
  'XPF',
];
const THREE_DECIMAL_CURRENCIES = ['BHD', 'JOD', 'KWD', 'OMR', 'TND'];

export const STRIPE_STATUS_COLORS = {
  active: 'teal',
  paid: 'teal',
  trialing: 'blue',
  open: 'amber',
  past_due: 'ruby',
  unpaid: 'ruby',
  uncollectible: 'ruby',
};

export const stripeCurrencyDigits = currency => {
  const code = currency.toUpperCase();
  if (ZERO_DECIMAL_CURRENCIES.includes(code)) return 0;
  if (THREE_DECIMAL_CURRENCIES.includes(code)) return 3;
  return 2;
};

// Stripe counts money in the smallest unit of a currency: 5000 is 50.00 USD and 5000 JPY.
export const toStripeAmount = (amount, currency) =>
  Math.round(Number(amount) * 10 ** stripeCurrencyDigits(currency));

export const fromStripeAmount = (amount, currency) =>
  Number(amount) / 10 ** stripeCurrencyDigits(currency);

export const formatStripeAmount = (
  amount,
  currency,
  { preservePrecision = false } = {}
) => {
  const code = currency.toUpperCase();
  const digits = stripeCurrencyDigits(code);
  const fractionalDigits = preservePrecision
    ? (String(amount).split('.')[1] || '').replace(/0+$/, '').length
    : 0;
  return new Intl.NumberFormat(undefined, {
    style: 'currency',
    currency: code,
    minimumFractionDigits: digits,
    maximumFractionDigits: digits + fractionalDigits,
  }).format(Number(amount) / 10 ** digits);
};
