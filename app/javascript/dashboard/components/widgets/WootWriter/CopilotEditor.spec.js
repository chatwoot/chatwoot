import { mount } from '@vue/test-utils';
import { afterEach, describe, expect, it, vi } from 'vitest';
import CopilotEditor from './CopilotEditor.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

let view = null;

// The component keeps its EditorView in a module local, so subclass it to
// reach the DOM event handlers it registers.
vi.mock('@chatwoot/prosemirror-schema', async importOriginal => {
  const actual = await importOriginal();
  class TrackedEditorView extends actual.EditorView {
    constructor(...args) {
      super(...args);
      view = this;
    }
  }
  return { ...actual, EditorView: TrackedEditorView };
});

// jsdom has no layout, and ProseMirror measures the caret through Range rects.
const zeroRect = { top: 0, bottom: 0, left: 0, right: 0, width: 0, height: 0 };
Range.prototype.getClientRects = () => [zeroRect];
Range.prototype.getBoundingClientRect = () => zeroRect;
Element.prototype.scrollIntoView = () => {};

let wrapper = null;

afterEach(() => {
  wrapper?.unmount();
  wrapper = null;
});

const mountEditor = (props = {}) => {
  wrapper = mount(CopilotEditor, {
    props: { modelValue: 'make it shorter', autofocus: false, ...props },
    attachTo: document.body,
  });
};

const editorKeydown = init => {
  const event = new KeyboardEvent('keydown', {
    key: 'Enter',
    code: 'Enter',
    cancelable: true,
    ...init,
  });
  view.someProp('handleDOMEvents', handlers => handlers.keydown?.(view, event));
  return event;
};

describe('CopilotEditor', () => {
  it('sends on a normal Enter', () => {
    mountEditor();
    editorKeydown({});
    expect(wrapper.emitted('send')).toHaveLength(1);
  });

  it('does not send while an IME composition is active', () => {
    mountEditor();
    editorKeydown({ isComposing: true });
    expect(wrapper.emitted('send')).toBeUndefined();
  });

  it('does not send when WebKit reports the composition only through keyCode 229', () => {
    mountEditor();
    editorKeydown({ keyCode: 229 });
    expect(wrapper.emitted('send')).toBeUndefined();
  });

  it('shows agentNote separately from the generated draft when present', () => {
    mountEditor({
      generatedContent: 'Customer-facing draft',
      agentNote: 'Check account billing first.',
    });

    const note = wrapper.find('[data-testid="copilot-agent-note"]');
    expect(note.exists()).toBe(true);
    expect(note.text()).toContain('Check account billing first.');
    expect(wrapper.find('.copilot-suggestion').text()).not.toContain(
      'Check account billing first.'
    );
  });

  it.each([
    ['Hello! Your order was shipped.', 'ltr'],
    ['سلام! سفارش شما ارسال شد.', 'rtl'],
  ])('shows the draft "%s" in its own direction', (draft, direction) => {
    mountEditor({ generatedContent: draft });

    expect(wrapper.find('.copilot-suggestion p').attributes('dir')).toBe(
      direction
    );
  });

  it('does not render the agent note banner when agentNote is empty', () => {
    mountEditor({ generatedContent: 'Customer-facing draft' });

    expect(wrapper.find('[data-testid="copilot-agent-note"]').exists()).toBe(
      false
    );
  });
});
