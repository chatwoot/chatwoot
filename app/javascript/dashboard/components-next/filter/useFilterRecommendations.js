import { ref } from 'vue';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useTranslationPlan } from 'dashboard/composables/useTranslationPlan';
import FilterRecommendationsApi from 'dashboard/api/filterRecommendations';
import {
  buildFiltersFromRecommendations,
  incompleteFilterIndexes,
  mergeRecommendedFilters,
} from './helper/filterHelper';

export const DESCRIBE_STATE = {
  PENDING: 'pending',
  BUILT: 'built',
  EMPTY: 'empty',
  FAILED: 'failed',
};

const AUTOMATION_FILTER_TYPE = 'automation';

/**
 * Builds filter rows from a plain-English description.
 * @param {'conversation'|'contact'|'automation'} filterType - What the filters apply to
 * @param {import('vue').ComputedRef<Array>} filterTypes - The filter types the form offers
 * @param {import('vue').Ref<Array>} filters - The filter rows of the form
 * @param {Object} [options]
 * @param {(row: Object) => Object} [options.toRow] - Converts a built row to the form's row shape
 */
export function useFilterRecommendations(
  filterType,
  filterTypes,
  filters,
  { toRow = row => row } = {}
) {
  // Building filters from a description follows the same paid-plan rule as translation.
  const { isAvailable: canDescribeFilters } = useTranslationPlan();
  const { run, abort } = useAbortableRequest();
  // The description being built and its state, shown with the rows. Null when idle.
  const describeStatus = ref(null);
  let filtersBeforeBuild = null;
  let lastRequest = null;

  const describeFilters = async (query, index) => {
    lastRequest = { query, index };
    describeStatus.value = {
      query,
      state: DESCRIBE_STATE.PENDING,
      rows:
        index === undefined ? incompleteFilterIndexes(filters.value) : [index],
    };
    try {
      // An automation event offers its own conditions, so the API only considers those.
      const attributeKeys =
        filterType === AUTOMATION_FILTER_TYPE
          ? filterTypes.value
              .filter(type => type.attributeKey && !type.disabled)
              .map(type => type.attributeKey)
          : undefined;
      const response = await run(signal =>
        FilterRecommendationsApi.create(
          { query, filterType, attributeKeys },
          { signal }
        )
      );
      // Stopped, or a newer description superseded this one and owns the status now.
      if (response === undefined) return;

      const payload = response.data.payload;
      if (!payload) {
        describeStatus.value = { query, state: DESCRIBE_STATE.FAILED };
        return;
      }

      const recommendedFilters = buildFiltersFromRecommendations(
        payload,
        filterTypes.value
      );
      if (!recommendedFilters.length) {
        describeStatus.value = { query, state: DESCRIBE_STATE.EMPTY };
        return;
      }

      const builtRows = recommendedFilters.map(toRow);
      const nextFilters =
        index === undefined
          ? mergeRecommendedFilters(filters.value, builtRows)
          : filters.value.toSpliced(index, 1, ...builtRows);
      filtersBeforeBuild = filters.value;
      filters.value = nextFilters;
      describeStatus.value = {
        query,
        state: DESCRIBE_STATE.BUILT,
        count: builtRows.length,
        rows: builtRows.map(row => nextFilters.indexOf(row)),
      };
    } catch {
      describeStatus.value = { query, state: DESCRIBE_STATE.FAILED };
    }
  };

  const stopDescribing = () => {
    abort();
    describeStatus.value = null;
  };

  const undoDescribe = () => {
    filters.value = filtersBeforeBuild;
    describeStatus.value = null;
  };

  const retryDescribe = () => {
    describeFilters(lastRequest.query, lastRequest.index);
  };

  return {
    canDescribeFilters,
    describeStatus,
    describeFilters,
    stopDescribing,
    undoDescribe,
    retryDescribe,
  };
}
