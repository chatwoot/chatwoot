let activeI18n;

// The quoted-email helper runs outside component setup, so it cannot call
// useI18n(). The dashboard entrypoint registers the same instance the app uses.
export const registerDashboardI18n = i18n => {
  activeI18n = i18n;
};

export const getDashboardI18n = () => activeI18n;

export const dashboardLocale = () => {
  const locale = activeI18n?.global?.locale;
  if (typeof locale === 'string') return locale || 'en';
  return locale?.value || 'en';
};
