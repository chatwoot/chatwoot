import { mount } from '@vue/test-utils';
import { describe, expect, it, vi } from 'vitest';
import CopilotReplyBottomPanel from './CopilotReplyBottomPanel.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/utils/useKbd', () => ({
  useKbd: () => ({ value: '⌘+Enter' }),
}));

describe('CopilotReplyBottomPanel', () => {
  it('keeps Discard enabled while generating so a pending suggestion can be cancelled', async () => {
    const wrapper = mount(CopilotReplyBottomPanel, {
      props: { isGeneratingContent: true },
    });

    const buttons = wrapper.findAll('button');
    const discardButton = buttons[0];
    const acceptButton = buttons[1];

    expect(discardButton.attributes('disabled')).toBeUndefined();
    expect(acceptButton.attributes('disabled')).toBeDefined();

    await discardButton.trigger('click');
    expect(wrapper.emitted('cancel')).toHaveLength(1);
  });
});
