export const buildSearchParamsWithLocale = search => {
  // [TODO] for now this works, but we will need to find a way to get the locale from the root component
  const locale = window.WOOT_WIDGET.$root.$i18n.locale;
  const params = new URLSearchParams(search);
  params.append('locale', locale);

  return `?${params}`;
};

export const getLocale = (search = '') => {
  return new URLSearchParams(search).get('locale');
};

export const buildPopoutURL = ({
  origin,
  conversationCookie,
  websiteToken,
  locale,
}) => {
  const popoutUrl = new URL('/widget', origin);
  if (!['http:', 'https:'].includes(popoutUrl.protocol)) {
    throw new Error('Popout URL must use http or https');
  }
  popoutUrl.searchParams.append('cw_conversation', conversationCookie);
  popoutUrl.searchParams.append('website_token', websiteToken);
  popoutUrl.searchParams.append('locale', locale);

  return popoutUrl.toString();
};

export const getArticleViewerURL = (link, origin = window.location.origin) => {
  if (typeof link !== 'string') return '';
  try {
    const url = new URL(link, origin);
    if (url.origin !== origin || !url.pathname.startsWith('/hc/')) return '';
    return url.href;
  } catch (e) {
    return '';
  }
};
