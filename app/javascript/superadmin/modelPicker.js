const SELECTED_ID = 'captain-model-selected';

// One list of models serves every model field on the page. It opens under the field in use and narrows as the
// admin types. The field stays a text input, and the server rejects a model that is not on the list.
export const initializeModelPicker = () => {
  const list = document.querySelector('[data-model-options]');
  if (!list) return;

  let input;
  let selected;

  const visibleOptions = () => [
    ...list.querySelectorAll('[data-model-option]:not([hidden])'),
  ];

  const select = option => {
    selected?.setAttribute('aria-selected', 'false');
    selected?.removeAttribute('id');
    selected = option;
    selected?.setAttribute('aria-selected', 'true');
    selected?.setAttribute('id', SELECTED_ID);
    selected?.scrollIntoView({ block: 'nearest' });
  };

  const optionEligible = (option, allowedListed, allowRegistry) => {
    if (option.dataset.registryModel === 'true') return allowRegistry;
    return !allowedListed || allowedListed.has(option.dataset.modelOption);
  };

  const filter = query => {
    const terms = query.toLowerCase().split(/\s+/).filter(Boolean);
    const allowedListed = input.dataset.listedModels
      ? new Set(input.dataset.listedModels.split(/\s+/).filter(Boolean))
      : null;
    const allowRegistry = input.dataset.allowRegistry !== 'false';
    list.querySelectorAll('[data-model-group]').forEach(group => {
      const options = [...group.querySelectorAll('[data-model-option]')];
      options.forEach(option => {
        const text =
          `${group.dataset.modelGroup} ${option.textContent}`.toLowerCase();
        option.hidden =
          !optionEligible(option, allowedListed, allowRegistry) ||
          !terms.every(term => text.includes(term));
      });
      group.hidden = options.every(option => option.hidden);
    });
  };

  const close = () => {
    if (!input) return;
    list.hidden = true;
    input.setAttribute('aria-expanded', 'false');
    input.removeAttribute('aria-activedescendant');
    input = null;
  };

  // Opening on focus lists every model with the field's own model selected; typing narrows the list.
  const open = (field, query) => {
    if (input !== field) close();
    input = field;
    input.closest('[data-model-picker]').append(list);
    filter(query);
    list.hidden = false;
    const options = visibleOptions();
    select(
      options.find(option => option.dataset.modelOption === input.value) ||
        options[0]
    );
    input.setAttribute('aria-expanded', 'true');
    input.setAttribute('aria-activedescendant', SELECTED_ID);
  };

  const choose = option => {
    input.value = option.dataset.modelOption;
    close();
  };

  document.addEventListener('focusin', event => {
    if (event.target.matches('[data-model-input]')) open(event.target, '');
    else close();
  });

  document.addEventListener('input', event => {
    if (!event.target.matches('[data-model-input]')) return;
    open(event.target, event.target.value);
  });

  document.addEventListener('click', event => {
    const field = event.target.closest('[data-model-input]');
    if (field && !input) open(field, '');
    else if (!event.target.closest('[data-model-picker]')) close();
  });

  document.addEventListener('keydown', event => {
    if (!input || event.isComposing || event.keyCode === 229) return;

    const options = visibleOptions();
    const index = options.indexOf(selected);
    if (event.key === 'ArrowDown') {
      select(options[(index + 1) % options.length]);
    } else if (event.key === 'ArrowUp') {
      select(options.at(Math.max(index, 0) - 1));
    } else if (event.key === 'Enter') {
      // Enter picks a model. It must not submit the form while the list is open.
      if (selected) choose(selected);
    } else if (event.key === 'Escape') {
      close();
    } else {
      return;
    }
    event.preventDefault();
  });

  // Keeps the focus in the field, so a click on the list does not close it first.
  list.addEventListener('pointerdown', event => event.preventDefault());

  list.addEventListener('pointermove', event => {
    const option = event.target.closest('[data-model-option]');
    if (option && option !== selected) select(option);
  });

  list.addEventListener('click', event => {
    const option = event.target.closest('[data-model-option]');
    if (option) choose(option);
  });
};
