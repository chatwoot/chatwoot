import { shallowMount } from '@vue/test-utils';
import ConversationCardExpanded from '../ConversationCardExpanded.vue';
import InstagramCommentBadge from 'dashboard/components-next/Conversation/InstagramCommentBadge.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

describe('ConversationCardExpanded', () => {
  const mountCard = additionalAttributes =>
    shallowMount(ConversationCardExpanded, {
      props: {
        chat: {
          id: 1,
          messages: [],
          labels: [],
          additional_attributes: additionalAttributes,
        },
        currentContact: { name: 'Jane' },
      },
      global: { mocks: { $t: key => key } },
    });

  it('marks conversations started by an Instagram comment', () => {
    const wrapper = mountCard({ type: 'instagram_comment' });

    expect(wrapper.findComponent(InstagramCommentBadge).exists()).toBe(true);
  });

  it('does not mark direct message conversations', () => {
    const wrapper = mountCard({});

    expect(wrapper.findComponent(InstagramCommentBadge).exists()).toBe(false);
  });
});
