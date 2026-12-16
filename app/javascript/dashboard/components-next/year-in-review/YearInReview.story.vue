<script setup>
import { ref } from 'vue';
import { useStore } from 'vuex';
import { useRouter } from 'vue-router';
import YearInReviewBanner from './YearInReviewBanner.vue';
import YearInReviewModal from './YearInReviewModal.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const ACCOUNT_ID = 1;
const REVIEW_KEY = `year_in_review_${ACCOUNT_ID}_2026`;

const busyYear = {
  year: 2026,
  total_conversations: 1740,
  replies_sent: 13913,
  private_notes_sent: 483,
  resolved_conversations: 1090,
  busiest_day: { date: '2026-03-10', count: 117 },
  busiest_hour: 13,
  avg_first_response_seconds: 4159,
  csat: { total: 536, average_rating: 4.8, five_star_count: 284 },
};

const typicalYear = {
  year: 2026,
  total_conversations: 15,
  replies_sent: 92,
  private_notes_sent: 0,
  resolved_conversations: 2,
  busiest_day: { date: '2026-06-18', count: 10 },
  busiest_hour: 13,
  avg_first_response_seconds: 0,
  csat: null,
};

const largeYear = {
  year: 2026,
  total_conversations: 306253,
  replies_sent: 1660118,
  private_notes_sent: 325037,
  resolved_conversations: 316868,
  busiest_day: { date: '2026-11-27', count: 20399 },
  busiest_hour: 23,
  avg_first_response_seconds: 15667954,
  csat: { total: 2784, average_rating: 5, five_star_count: 2503 },
};

const store = useStore();
const router = useRouter();

router.addRoute({
  path: '/app/accounts/:accountId/:rest(.*)*',
  component: { render: () => null },
});
router.push(`/app/accounts/${ACCOUNT_ID}/year-in-review`);

const setReview = review => {
  store.commit('SET_CURRENT_USER', {
    id: 1,
    name: 'Sam Rivera',
    available_name: 'Sam Rivera',
    ui_settings: { [REVIEW_KEY]: review },
  });
};

setReview(busyYear);

const openReview = ref(null);

const open = review => {
  setReview(review);
  openReview.value = review;
};
</script>

<template>
  <Story
    title="Components/YearInReview/Wrapped"
    :layout="{ type: 'grid', width: '320px' }"
  >
    <Variant title="Sidebar banner">
      <div class="w-64 py-2 bg-n-background">
        <YearInReviewBanner />
      </div>
    </Variant>

    <Variant title="Busy year (p90)">
      <Button label="Open Wrapped" @click="open(busyYear)" />
      <YearInReviewModal
        :show="openReview === busyYear"
        @close="openReview = null"
      />
    </Variant>

    <Variant title="Typical year (median)">
      <Button label="Open Wrapped" @click="open(typicalYear)" />
      <YearInReviewModal
        :show="openReview === typicalYear"
        @close="openReview = null"
      />
    </Variant>

    <Variant title="Very large numbers (high)">
      <Button label="Open Wrapped" @click="open(largeYear)" />
      <YearInReviewModal
        :show="openReview === largeYear"
        @close="openReview = null"
      />
    </Variant>
  </Story>
</template>
