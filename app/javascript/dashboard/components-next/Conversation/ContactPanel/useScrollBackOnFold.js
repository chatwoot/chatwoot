import { ref, watch } from 'vue';

export const useScrollBackOnFold = isUnfolded => {
  const keptRowsRef = ref(null);

  watch(isUnfolded, unfolded => {
    if (!unfolded) keptRowsRef.value.scrollIntoView({ block: 'nearest' });
  });

  return keptRowsRef;
};
