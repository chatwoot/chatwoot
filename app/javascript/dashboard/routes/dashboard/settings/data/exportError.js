export function exportErrorMessage(error, t) {
  const data = error.response?.data;
  if (data?.code === 'export_limit_reached') {
    const { limit, in_use: inUse } = data.capacity;
    return inUse >= limit
      ? t('CONVERSATION_EXPORT.LIMIT', { count: limit })
      : t('DATA_EXPORTS.SLOT_AVAILABLE');
  }
  if (data?.code === 'export_retry_unavailable') {
    return t('DATA_EXPORTS.RETRY_UNAVAILABLE');
  }
  return data?.message || t('DATA_EXPORTS.ERROR');
}
