import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { REVIEW_YEAR, hasReviewActivity } from './slides';

export const useYearInReview = () => {
  const { uiSettings } = useUISettings();
  const accountId = useMapGetter('getCurrentAccountId');

  const review = computed(() => {
    const key = `year_in_review_${accountId.value}_${REVIEW_YEAR}`;
    return uiSettings.value?.[key] || null;
  });

  const isAvailable = computed(
    () => Boolean(review.value) && hasReviewActivity(review.value)
  );

  return { review, isAvailable };
};
