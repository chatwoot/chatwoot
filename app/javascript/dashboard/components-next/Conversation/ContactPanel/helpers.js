export const orderBySaved = (items, savedOrder = [], keyOf = item => item) => {
  const position = new Map(savedOrder.map((key, index) => [key, index]));
  return [...items].sort(
    (a, b) =>
      (position.get(keyOf(a)) ?? Infinity) -
      (position.get(keyOf(b)) ?? Infinity)
  );
};

export const withHiddenStaticKeys = (savedOrder = [], visibleOrder = []) => {
  const order = [...visibleOrder];
  const visible = new Set(visibleOrder);
  savedOrder
    .filter(key => key.startsWith('static-') && !visible.has(key))
    .forEach(staticKey => {
      const nextVisible = savedOrder
        .slice(savedOrder.indexOf(staticKey))
        .find(key => visible.has(key));
      if (nextVisible) order.splice(order.indexOf(nextVisible), 0, staticKey);
      else order.push(staticKey);
    });
  return order;
};

export const contactLocation = ({
  city = '',
  country = '',
  country_code: countryCode = '',
  location = '',
} = {}) => {
  const cityAndCountry = [city, country].filter(Boolean).join(', ');
  const hasValidCode = /^[a-z]{2}$/i.test(String(countryCode));
  return {
    text: cityAndCountry || location || '',
    countryCode: cityAndCountry && hasValidCode ? countryCode : '',
  };
};

export const contactSocialProfiles = ({
  social_profiles: profiles = {},
  screen_name: twitterScreenName = '',
  social_telegram_user_name: telegramUsername = '',
} = {}) => ({
  ...(profiles || {}),
  twitter: profiles?.twitter || twitterScreenName || '',
  telegram: profiles?.telegram || telegramUsername || '',
});

export const whatsappHandle = (additionalAttributes = {}) => {
  const handle =
    contactSocialProfiles(additionalAttributes).whatsapp ||
    additionalAttributes.social_whatsapp_user_name ||
    '';
  return String(handle).replace(/^@+/, '');
};

export const reorderWithinSlots = (savedOrder, reorderedNames) => {
  const moved = new Set(reorderedNames);
  const queue = [...reorderedNames];
  return savedOrder.map(item =>
    moved.has(item.name) ? { name: queue.shift() } : item
  );
};
