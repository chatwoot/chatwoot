import { Selection } from '@chatwoot/prosemirror-schema';
import { flushPromises, mount } from '@vue/test-utils';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { nextTick } from 'vue';
import { createStore } from 'vuex';
import { uploadFile } from 'dashboard/helper/uploadHelper';
import Editor from './Editor.vue';
import KeyboardEmojiSelector from './keyboardEmojiSelector.vue';
import CannedResponse from '../conversation/CannedResponse.vue';
import TagAgents from '../conversation/TagAgents.vue';

vi.mock('dashboard/helper/uploadHelper', () => ({
  uploadFile: vi.fn(),
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 } }),
  useRouter: () => ({ push: vi.fn() }),
}));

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

const store = createStore({
  getters: {
    getUISettings: () => ({
      editor_message_key: 'enter',
      channel_email_signature_enabled: true,
    }),
    getSelectedChat: () => ({}),
    'globalConfig/get': () => ({}),
    'globalConfig/isOnChatwootCloud': () => false,
    'accounts/getAccount': () => () => ({}),
    'accounts/getUIFlags': () => ({}),
    'accounts/isFeatureEnabledonAccount': () => (_accountId, feature) =>
      feature === 'captain_tasks',
    'draftMessages/getReplyEditorMode': () => 'reply',
  },
});

let wrapper = null;

afterEach(() => {
  wrapper?.unmount();
  wrapper = null;
});

const mountEditor = ({ props = {}, attrs = {}, stubs = {} } = {}) => {
  wrapper = mount(Editor, {
    props: { modelValue: 'thanks for reaching ou', ...props },
    attrs,
    global: { plugins: [store], stubs },
    attachTo: document.body,
  });
};

// Runs the editor's own keydown handler, without ProseMirror's keymap, so the
// assertion is about what this component does with the event.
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

const image = new File(['image'], 'dashboard.png', { type: 'image/png' });
const textFile = new File(['notes'], 'notes.txt', { type: 'text/plain' });

const editorPaste = (files, text = '') => {
  const event = {
    clipboardData: { files, getData: () => text },
    preventDefault: vi.fn(),
  };
  view.someProp('handleDOMEvents', handlers => handlers.paste?.(view, event));
};

const editorDrop = files => {
  const event = { dataTransfer: { files }, preventDefault: vi.fn() };
  view.someProp('handleDOMEvents', handlers => handlers.drop?.(view, event));
  return event;
};

const lastContent = () => wrapper.emitted('update:modelValue').at(-1)[0];

describe('Editor', () => {
  describe('images in the canned response editor', () => {
    beforeEach(() => {
      uploadFile.mockReset();
      uploadFile.mockResolvedValue({ fileUrl: 'https://cdn.test/shot.png' });
    });

    it('writes a pasted image into the message', async () => {
      mountEditor({ props: { channelType: 'Context::CannedResponse' } });

      editorPaste([image]);
      await flushPromises();

      expect(uploadFile).toHaveBeenCalledWith(image);
      expect(lastContent()).toContain('![](https://cdn.test/shot.png)');
    });

    it('writes a pasted image into the message when the clipboard also has text', async () => {
      mountEditor({ props: { channelType: 'Context::CannedResponse' } });

      editorPaste([image], 'dashboard.png');
      await flushPromises();

      expect(uploadFile).toHaveBeenCalledWith(image);
      expect(lastContent()).toContain('![](https://cdn.test/shot.png)');
    });

    it('reports when an image upload starts and ends', async () => {
      mountEditor({ props: { channelType: 'Context::CannedResponse' } });

      editorPaste([image]);
      expect(wrapper.emitted('toggleImageUpload')).toEqual([[true]]);

      await flushPromises();
      expect(wrapper.emitted('toggleImageUpload')).toEqual([[true], [false]]);
    });

    it('writes a dropped image into the message and skips other files', async () => {
      mountEditor({ props: { channelType: 'Context::CannedResponse' } });

      const event = editorDrop([textFile, image]);
      await flushPromises();

      expect(event.preventDefault).toHaveBeenCalled();
      expect(uploadFile).toHaveBeenCalledTimes(1);
      expect(lastContent()).toContain('![](https://cdn.test/shot.png)');
    });

    it('leaves a pasted image to the reply box on a conversation channel', async () => {
      mountEditor({ props: { channelType: 'Channel::WebWidget' } });

      editorPaste([image]);
      await flushPromises();

      expect(uploadFile).not.toHaveBeenCalled();
    });
  });

  describe('Enter with enter-to-send enabled', () => {
    it('prevents the line break on a normal Enter', () => {
      mountEditor();
      expect(editorKeydown({}).defaultPrevented).toBe(true);
    });

    it('leaves Enter alone while an IME composition is active', () => {
      mountEditor();
      expect(editorKeydown({ isComposing: true }).defaultPrevented).toBe(false);
    });

    it('leaves Enter alone when WebKit reports the composition only through keyCode 229', () => {
      mountEditor();
      expect(editorKeydown({ keyCode: 229 }).defaultPrevented).toBe(false);
    });
  });

  describe('a trigger typed in front of existing text', () => {
    const stubs = { CannedResponse: true, KeyboardEmojiSelector: true };

    const typeAtStart = async text => {
      const start = Selection.atStart(view.state.doc);
      view.dispatch(view.state.tr.setSelection(start).insertText(text));
      await nextTick();
    };

    it('searches for nothing until something is typed after it', async () => {
      mountEditor({ props: { modelValue: 'refund' }, stubs });
      await typeAtStart('/');

      expect(wrapper.findComponent(CannedResponse).props('searchKey')).toBe('');
    });

    it('keeps that text when the pick is inserted', async () => {
      mountEditor({ props: { modelValue: 'refund' }, stubs });
      await typeAtStart('/');

      wrapper.findComponent(CannedResponse).vm.$emit('replace', 'Hello');
      await nextTick();

      expect(wrapper.emitted('update:modelValue').at(-1)).toEqual([
        'Hello refund',
      ]);
    });

    it('does not open the emoji picker for a lone colon', async () => {
      mountEditor({ props: { modelValue: 'refund' }, stubs });
      await typeAtStart(':');

      expect(wrapper.findComponent(KeyboardEmojiSelector).exists()).toBe(false);
    });
  });

  describe('mention list in a private note', () => {
    const mountNote = async () => {
      mountEditor({
        props: { modelValue: '', isPrivate: true, overrideLineBreaks: true },
        stubs: { TagAgents: true },
      });
      view.dispatch(view.state.tr.insertText('@di'));
      await nextTick();
      return wrapper.findComponent(TagAgents);
    };

    const setMatches = async (list, hasMatches) => {
      list.vm.$emit('update:hasMatches', hasMatches);
      await nextTick();
    };

    const press = (key, keyCode) =>
      view.dom.dispatchEvent(
        new KeyboardEvent('keydown', {
          key,
          keyCode,
          bubbles: true,
          cancelable: true,
        })
      );

    const pressEnter = () => press('Enter', 13);

    it('counts as open only while somebody matches', async () => {
      const list = await mountNote();
      await setMatches(list, true);
      await setMatches(list, false);

      expect(wrapper.emitted('toggleUserMention')).toEqual([[true], [false]]);
    });

    it('keeps the arrow and Tab keys from the bullet list being typed in', async () => {
      mountEditor({
        props: { modelValue: '- first\n- second', isPrivate: true },
        stubs: { TagAgents: true },
      });
      const end = Selection.atEnd(view.state.doc);
      view.dispatch(view.state.tr.setSelection(end).insertText(' @di'));
      await nextTick();
      await setMatches(wrapper.findComponent(TagAgents), true);
      const note = view.state.doc.toJSON();

      press('ArrowDown', 40);
      press('Tab', 9);

      expect(view.state.doc.toJSON()).toEqual(note);
    });

    it('takes Enter only while somebody matches', async () => {
      const list = await mountNote();
      await setMatches(list, true);
      pressEnter();
      expect(view.state.doc.childCount).toBe(1);

      await setMatches(list, false);
      pressEnter();
      expect(view.state.doc.childCount).toBe(2);
    });
  });

  describe('writing direction', () => {
    const placeholder = 'Type here';
    const type = text => view.dispatch(view.state.tr.insertText(text));

    it.each([
      ['English', 'Hello! How can I help?', 'ltr'],
      ['Persian', 'سلام! چطور کمکتان کنم؟', 'rtl'],
      ['Arabic', 'مرحبا! كيف أساعدك؟', 'rtl'],
      ['Hebrew', 'שלום! איך אפשר לעזור?', 'rtl'],
      ['Persian with a Latin first word', 'iPhone 15 موجود است', 'rtl'],
    ])('shows a saved %s draft in its own direction', (_, draft, direction) => {
      mountEditor({ props: { modelValue: draft } });

      expect(view.dom.getAttribute('dir')).toBe(direction);
      expect(view.dom.classList).toContain('resizable-editor-body');
    });

    it('follows the text while it is typed and cleared', () => {
      mountEditor({ props: { modelValue: '', placeholder } });
      expect(view.dom.hasAttribute('dir')).toBe(false);

      type('سلام');
      expect(view.dom.getAttribute('dir')).toBe('rtl');

      view.dispatch(view.state.tr.delete(1, view.state.doc.content.size - 1));
      expect(view.dom.hasAttribute('dir')).toBe(false);

      type('Hello');
      expect(view.dom.getAttribute('dir')).toBe('ltr');
    });

    it('ignores the signature until something is written', () => {
      mountEditor({
        props: {
          modelValue: '\n\n--\n\nSanaz, Support team',
          signature: 'Sanaz, Support team',
          allowSignature: true,
          channelType: 'Channel::Email',
        },
      });
      expect(view.dom.textContent).toContain('Sanaz');
      expect(view.dom.hasAttribute('dir')).toBe(false);

      view.dispatch(view.state.tr.insertText('سلام', 1));
      expect(view.dom.getAttribute('dir')).toBe('rtl');
    });

    it('shows numbers in reading order without changing the message', () => {
      mountEditor({ props: { modelValue: 'تلفن 021-88776655 است' } });

      expect(view.dom.querySelector('bdo[dir="ltr"]').textContent).toBe(
        '021-88776655'
      );
      expect(view.state.doc.textContent).toBe('تلفن 021-88776655 است');
    });

    it('changes when another draft is loaded', async () => {
      mountEditor({ props: { modelValue: 'Hello', editorId: 'reply-1' } });

      await wrapper.setProps({ modelValue: 'سلام', editorId: 'reply-2' });

      expect(view.dom.getAttribute('dir')).toBe('rtl');
    });

    it('opens the formatting menu on the side where the selected text starts', () => {
      const selectAll = () =>
        view.dispatch(
          view.state.tr.setSelection(
            Selection.fromJSON(view.state.doc, {
              type: 'text',
              anchor: 1,
              head: view.state.doc.content.size - 1,
            })
          )
        );
      const side = name =>
        wrapper.element.style.getPropertyValue(`--selection-${name}`);
      const attrs = { class: 'popover-prosemirror-menu' };

      mountEditor({ props: { modelValue: 'سلام' }, attrs });
      selectAll();
      expect(side('left')).toBe('auto');
      expect(side('right')).toMatch(/px$/);
      wrapper.unmount();

      mountEditor({ props: { modelValue: 'Hello' }, attrs });
      selectAll();
      expect(side('left')).toMatch(/px$/);
      expect(side('right')).toBe('auto');
    });
  });

  describe('AI menu opened from the floating toolbar', () => {
    it('stays anchored to the selection when the editor loses focus', async () => {
      mountEditor({
        props: { channelType: 'Channel::Email' },
        attrs: { class: 'popover-prosemirror-menu' },
      });
      const selection = Selection.fromJSON(view.state.doc, {
        type: 'text',
        anchor: 1,
        head: 7,
      });
      view.dispatch(view.state.tr.setSelection(selection));
      await wrapper.find('.ProseMirror-copilot').trigger('mousedown');

      view.dom.dispatchEvent(new FocusEvent('blur'));
      await nextTick();

      const menu = wrapper.find('.copilot-editor-menu');
      expect(menu.classes()).toContain('selection-menu');
    });
  });
});
