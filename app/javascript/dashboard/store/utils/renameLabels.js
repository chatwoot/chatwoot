// `newTitles` is a Map from each old title to its new title.
export const renameLabels = (labels, newTitles) =>
  labels.map(title => newTitles.get(title) ?? title);

// For stores that keep label titles by record id.
export const renameLabelRecords = ($state, newTitles) => {
  $state.records = Object.fromEntries(
    Object.entries($state.records).map(([id, labels]) => [
      id,
      labels && renameLabels(labels, newTitles),
    ])
  );
};
