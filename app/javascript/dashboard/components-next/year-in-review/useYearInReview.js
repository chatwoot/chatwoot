import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { REVIEW_YEAR } from './slides';

/**
 * The current member's Wrapped. It is built ahead of time into the user's
 * ui_settings, so Wrapped is offered only once the review is there.
 */
export const useYearInReview = () => {
  const { uiSettings } = useUISettings();
  const accountId = useMapGetter('getCurrentAccountId');

  const review = computed(() => {
    const key = `year_in_review_${accountId.value}_${REVIEW_YEAR}`;
    return uiSettings.value?.[key] || null;
  });

  const isAvailable = computed(() => Boolean(review.value));

  return { review, isAvailable };
};
