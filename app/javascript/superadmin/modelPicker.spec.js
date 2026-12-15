import { initializeModelPicker } from './modelPicker';

const option = (value, name, registry = false) =>
  `<div role="option" aria-selected="false" data-model-option="${value}" data-registry-model="${registry}"><span>${name}</span><span>${value}</span></div>`;

const PAGE = `
  <form>
    <div data-model-picker><input id="assistant" data-model-input></div>
    <div data-model-picker><input id="editor" data-model-input value="gpt-5.2"></div>
    <div data-model-picker><input id="language" data-model-input data-listed-models="gpt-6-luna" data-allow-registry="true"></div>
    <div data-model-picker><input id="audio" data-model-input data-listed-models="gpt-transcribe" data-allow-registry="false"></div>
    <button type="button" id="elsewhere"></button>
    <div data-model-options hidden>
      <div data-model-group="OpenAI">
        ${option('gpt-6-luna', 'GPT-6 Luna')}
        ${option('gpt-5.2', 'GPT-5.2')}
        ${option('gpt-transcribe', 'GPT Transcribe')}
      </div>
      <div data-model-group="Anthropic">
        ${option('anthropic:claude-haiku-5-5', 'Claude Haiku 5.5', true)}
        ${option('anthropic:claude-sonnet-5-5', 'Claude Sonnet 5.5', true)}
      </div>
    </div>
  </form>`;

// jsdom has no scrollIntoView.
Element.prototype.scrollIntoView = vi.fn();

describe('model picker', () => {
  let list;
  let submitted;

  const field = id => document.getElementById(id);
  const visible = () =>
    [...list.querySelectorAll('[data-model-option]:not([hidden])')].map(
      item => item.dataset.modelOption
    );
  const selected = () =>
    list.querySelector('[aria-selected="true"]')?.dataset.modelOption;
  const focus = id =>
    field(id).dispatchEvent(new FocusEvent('focusin', { bubbles: true }));
  const type = (id, value) => {
    field(id).value = value;
    field(id).dispatchEvent(new Event('input', { bubbles: true }));
  };
  const press = key => {
    const event = new KeyboardEvent('keydown', {
      key,
      bubbles: true,
      cancelable: true,
    });
    document.activeElement.dispatchEvent(event);
    return event;
  };

  // The listeners sit on the document, so the picker is set up once for the file.
  beforeAll(() => {
    document.body.innerHTML = PAGE;
    initializeModelPicker();
  });

  beforeEach(() => {
    list = document.querySelector('[data-model-options]');
    field('elsewhere').dispatchEvent(
      new FocusEvent('focusin', { bubbles: true })
    );
    field('assistant').value = '';
    field('editor').value = 'gpt-5.2';
    submitted = false;
    document.querySelector('form').onsubmit = () => {
      submitted = true;
    };
  });

  it('opens under the focused field with every model, and selects the model the field holds', () => {
    focus('editor');

    expect(list.hidden).toBe(false);
    expect(list.parentElement).toBe(field('editor').parentElement);
    expect(visible()).toHaveLength(5);
    expect(selected()).toBe('gpt-5.2');
    expect(field('editor').getAttribute('aria-expanded')).toBe('true');
  });

  it('filters listed and registry models to what the focused feature accepts', () => {
    focus('language');
    expect(visible()).toEqual([
      'gpt-6-luna',
      'anthropic:claude-haiku-5-5',
      'anthropic:claude-sonnet-5-5',
    ]);

    focus('audio');
    expect(visible()).toEqual(['gpt-transcribe']);
    expect(list.querySelector('[data-model-group="Anthropic"]').hidden).toBe(
      true
    );
  });

  it('narrows to the models that match every typed word, across name, reference and provider', () => {
    focus('assistant');
    type('assistant', 'anthropic sonnet');

    expect(visible()).toEqual(['anthropic:claude-sonnet-5-5']);
    expect(selected()).toBe('anthropic:claude-sonnet-5-5');
    expect(list.querySelector('[data-model-group="OpenAI"]').hidden).toBe(true);
  });

  it('picks the selected model with Enter without submitting the form', () => {
    field('assistant').focus();
    focus('assistant');
    type('assistant', 'claude');
    press('ArrowDown');
    const enter = press('Enter');

    expect(field('assistant').value).toBe('anthropic:claude-sonnet-5-5');
    expect(enter.defaultPrevented).toBe(true);
    expect(submitted).toBe(false);
    expect(list.hidden).toBe(true);
  });

  it('picks a clicked model', () => {
    focus('assistant');
    list.querySelector('[data-model-option="gpt-6-luna"]').click();

    expect(field('assistant').value).toBe('gpt-6-luna');
    expect(list.hidden).toBe(true);
  });

  it('keeps a mistyped name in the field and shows no model for it', () => {
    field('assistant').focus();
    focus('assistant');
    type('assistant', 'xai:grok-4.77');
    press('Enter');

    expect(visible()).toEqual([]);
    expect(field('assistant').value).toBe('xai:grok-4.77');
  });

  it('closes on Escape and when the focus leaves the field', () => {
    field('assistant').focus();
    focus('assistant');
    press('Escape');
    expect(list.hidden).toBe(true);

    focus('assistant');
    field('elsewhere').dispatchEvent(
      new FocusEvent('focusin', { bubbles: true })
    );
    expect(list.hidden).toBe(true);
  });
});
