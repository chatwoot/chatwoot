// `newTitles` is a Map from each old title to its new title.
export const renameLabels = (labels, newTitles) =>
  labels.map(title => newTitles.get(title) ?? title);

export const renameConversationLabels = (conversations, newTitles) => {
  conversations.forEach(conversation => {
    if (conversation.labels?.some(title => newTitles.has(title))) {
      conversation.labels = renameLabels(conversation.labels, newTitles);
    }
  });
};

// For stores that keep label titles by record id.
export const renameLabelRecords = ($state, newTitles) => {
  $state.records = Object.fromEntries(
    Object.entries($state.records).map(([id, labels]) => [
      id,
      labels && renameLabels(labels, newTitles),
    ])
  );
};
