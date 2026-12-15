import { ref } from 'vue';
import { useYearInReview } from '../useYearInReview';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';

vi.mock('dashboard/composables/store');
vi.mock('dashboard/composables/useUISettings');

const review = { year: 2026, total_conversations: 12 };

const setup = ({ accountId = 1, uiSettings = {} } = {}) => {
  useMapGetter.mockReturnValue(ref(accountId));
  useUISettings.mockReturnValue({ uiSettings: ref(uiSettings) });
  return useYearInReview();
};

describe('useYearInReview', () => {
  it('is unavailable until the review is built', () => {
    const { review: current, isAvailable } = setup();

    expect(current.value).toBeNull();
    expect(isAvailable.value).toBe(false);
  });

  it("returns the current account's review once it is built", () => {
    const { review: current, isAvailable } = setup({
      uiSettings: { year_in_review_1_2026: review },
    });

    expect(current.value).toEqual(review);
    expect(isAvailable.value).toBe(true);
  });

  it("ignores another account's review", () => {
    const { isAvailable } = setup({
      accountId: 2,
      uiSettings: { year_in_review_1_2026: review },
    });

    expect(isAvailable.value).toBe(false);
  });
});
