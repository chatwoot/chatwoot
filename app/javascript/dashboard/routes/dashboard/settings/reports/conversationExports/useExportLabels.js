import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Crowdin can deliver a partially translated group. Resolve each missing label
// from the English source while preserving Vue I18n's locale-chain lookup.
export function useExportLabels() {
  const { getLocaleMessage, tm, rt } = useI18n();
  const labels = (source, localized) =>
    Object.fromEntries(
      Object.entries({ ...source, ...localized }).map(([key, message]) => [
        key,
        rt(message),
      ])
    );
  const english = getLocaleMessage('en').CONVERSATION_EXPORT;
  return {
    columnLabels: computed(() =>
      labels(english.COLUMNS, tm('CONVERSATION_EXPORT.COLUMNS'))
    ),
    fieldLabels: computed(() =>
      labels(english.FIELDS, tm('CONVERSATION_EXPORT.FIELDS'))
    ),
    dateModeLabels: computed(() =>
      labels(english.MODES, tm('CONVERSATION_EXPORT.MODES'))
    ),
  };
}
