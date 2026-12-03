// Copilot runs as one assistant and searches its FAQs. Accounts that never saved this page, or whose saved assistant
// was deleted, get the first assistant in the list.
export const findSearchedAssistant = (settings, assistants) => {
  const savedAssistant = assistants.find(
    assistant => assistant.id === settings?.assistant_id
  );
  return savedAssistant || assistants[0] || null;
};
