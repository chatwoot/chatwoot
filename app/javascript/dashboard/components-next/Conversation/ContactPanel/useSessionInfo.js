import { computed } from 'vue';
import { getUnixTime } from 'date-fns';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { getLanguageName } from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { useSidebarConversation } from './useSidebarConversation';

export function useSessionInfo() {
  const { t } = useI18n();
  const { conversationId, contact } = useSidebarConversation();
  const metadataGetter = useMapGetter(
    'conversationMetadata/getConversationMetadata'
  );
  const exactTimestamp = useExactTimestamp({ showTimeZone: true });

  const attributes = computed(
    () =>
      metadataGetter.value(conversationId.value)?.additional_attributes || {}
  );

  const initiatedAt = computed(() => {
    const timestamp = attributes.value.initiated_at?.timestamp;
    if (!timestamp) return '';
    const date = new Date(timestamp);
    if (Number.isNaN(date.getTime())) return timestamp;
    return exactTimestamp(getUnixTime(date));
  });

  const browser = computed(() => attributes.value.browser || {});
  const versioned = (name, version) =>
    [name, version].filter(Boolean).join(' ');

  const rows = computed(() =>
    [
      {
        attributeKey: 'static-initiated-at',
        attributeDisplayName: t('CONTACT_PANEL.INITIATED_AT'),
        value: initiatedAt.value,
      },
      {
        attributeKey: 'static-browser-language',
        attributeDisplayName: t('CONTACT_PANEL.BROWSER_LANGUAGE'),
        value: getLanguageName(attributes.value.browser_language),
      },
      {
        attributeKey: 'static-referer',
        attributeDisplayName: t('CONTACT_PANEL.INITIATED_FROM'),
        value: attributes.value.referer,
        href: attributes.value.referer,
        copyable: true,
      },
      {
        attributeKey: 'static-browser',
        attributeDisplayName: t('CONTACT_PANEL.BROWSER'),
        value: versioned(
          browser.value.browser_name,
          browser.value.browser_version
        ),
      },
      {
        attributeKey: 'static-platform',
        attributeDisplayName: t('CONTACT_PANEL.OS'),
        value: versioned(
          browser.value.platform_name,
          browser.value.platform_version
        ),
      },
      {
        attributeKey: 'static-ip-address',
        attributeDisplayName: t('CONTACT_PANEL.IP_ADDRESS'),
        value: contact.value?.additional_attributes?.created_at_ip,
        copyable: true,
      },
    ]
      .filter(row => !!row.value)
      .map(row => ({ ...row, static: true }))
  );

  return { rows };
}
