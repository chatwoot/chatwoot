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

  it('stays unavailable when the built review has no activity', () => {
    const emptyReview = {
      year: 2026,
      total_conversations: 0,
      replies_sent: 0,
      private_notes_sent: 0,
      resolved_conversations: 0,
      busiest_day: null,
      busiest_hour: null,
      avg_first_response_seconds: 0,
      csat: null,
    };
    const { review: current, isAvailable } = setup({
      uiSettings: { year_in_review_1_2026: emptyReview },
    });

    expect(current.value).toEqual(emptyReview);
    expect(isAvailable.value).toBe(false);
  });

  it("ignores another account's review", () => {
    const { isAvailable } = setup({
      accountId: 2,
      uiSettings: { year_in_review_1_2026: review },
    });

    expect(isAvailable.value).toBe(false);
  });
});
