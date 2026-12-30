import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { createStore } from 'vuex';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import { domPurifyConfig } from 'shared/helpers/HTMLSanitizer';
import ConversationAPI from 'dashboard/api/conversations';
import { useTrack } from 'dashboard/composables';
import CannedResponse from '../CannedResponse.vue';

const featureState = vi.hoisted(() => ({ isEnabled: true }));

vi.mock('dashboard/api/conversations', () => ({
  default: { getSuggestions: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ isCloudFeatureEnabled: () => featureState.isEnabled }),
}));

const markup = '<form><input name=field></form><img src=x>';

const pdf = {
  signed_id: 'signed-pdf',
  filename: 'guide.pdf',
  content_type: 'application/pdf',
};

const image = {
  signed_id: 'signed-image',
  filename: 'chart.png',
  content_type: 'image/png',
};

const imageInText =
  '![](http://localhost:3000/rails/active_storage/blobs/redirect/signed-image/chart.png)';

const mountPicker = ({
  searchKey = '',
  contactName = 'Jane Doe',
  attachmentChannel = { channelType: 'Channel::WebWidget' },
  content = 'Hello {{contact.name}}, thanks for writing in.',
  files,
  responses = [{ id: 1, short_code: 'greet', content, files }],
  conversation = null,
} = {}) => {
  const store = createStore({
    getters: {
      getCannedResponses: () => responses,
      getUIFlags: () => ({ fetchingList: false }),
      'accounts/isRTL': () => false,
    },
    actions: { getCannedResponse: () => {} },
  });

  return mount(CannedResponse, {
    props: { searchKey, variables: { 'contact.name': contactName } },
    global: {
      plugins: [store, [VueDOMPurifyHTML, domPurifyConfig]],
      provide: {
        attachmentChannel: ref(attachmentChannel),
        suggestionConversation: ref(conversation),
      },
      stubs: { teleport: true },
    },
  });
};

const listItem = wrapper => wrapper.find('li[role="option"]');

describe('CannedResponse', () => {
  it('does not match the contact name filled into a variable', () => {
    expect(listItem(mountPicker({ searchKey: 'jane' })).exists()).toBe(false);
  });

  it('highlights the search term in the title and preview', () => {
    const wrapper = mountPicker({ searchKey: 'hello' });

    const highlights = listItem(wrapper)
      .findAll('.text-n-blue-text')
      .map(node => node.text());
    expect(highlights).toEqual(['Hello']);
    expect(wrapper.text()).toContain('Hello Jane Doe, thanks for writing in.');
  });

  it('hands over the response with its files when it is selected', async () => {
    const wrapper = mountPicker({ files: [pdf] });

    await listItem(wrapper).trigger('click');

    expect(wrapper.emitted('replace')).toEqual([
      ['Hello {{contact.name}}, thanks for writing in.', [pdf]],
    ]);
  });

  it('lists the personal responses first, each kind under its heading', () => {
    const wrapper = mountPicker({
      responses: [
        { id: 1, short_code: 'refund-policy', content: 'Within 30 days' },
        {
          id: 2,
          short_code: 'refund-eta',
          content: 'Five to seven days',
          visibility: 'personal',
        },
      ],
    });

    expect(wrapper.findAll('li').map(node => node.text())).toEqual([
      'CANNED_MGMT.TABS.PERSONAL',
      expect.stringContaining('/refund-eta'),
      'CANNED_MGMT.TABS.SHARED',
      expect.stringContaining('/refund-policy'),
    ]);
  });

  describe('with a personal and a shared response that share a prefix', () => {
    const responses = [
      { id: 1, short_code: 'refund', content: 'Shared refund policy' },
      {
        id: 2,
        short_code: 'refund-notes',
        content: 'My refund notes',
        visibility: 'personal',
      },
    ];
    const highlighted = wrapper =>
      wrapper.find('li[aria-selected="true"]').text();

    it('keeps personal first and highlights the exact short code match', () => {
      const wrapper = mountPicker({ searchKey: 'Refund', responses });

      expect(listItem(wrapper).text()).toContain('/refund-notes');
      expect(highlighted(wrapper)).toContain('/refund\n');
    });

    it('highlights the exact match once the last letter is typed', async () => {
      const wrapper = mountPicker({ searchKey: 'refun', responses });
      expect(highlighted(wrapper)).toContain('/refund-notes');

      await wrapper.find('input').setValue('refund');

      expect(highlighted(wrapper)).toContain('/refund\n');
    });

    it('highlights the first response when no short code matches exactly', () => {
      const wrapper = mountPicker({ searchKey: 'ref', responses });

      expect(highlighted(wrapper)).toContain('/refund-notes');
    });
  });

  describe('with suggestions for the conversation', () => {
    const responses = [
      { id: 1, short_code: 'greeting', content: 'Hello there' },
      { id: 2, short_code: 'refund-eta', content: 'Five to seven days' },
      { id: 3, short_code: 'shipping', content: 'Ships in two days' },
    ];
    const conversationWith = (id, lastMessageId = 10) => ({
      id,
      messages: [{ id: lastMessageId, message_type: 0, private: false }],
    });
    const suggest = (...ids) =>
      ConversationAPI.getSuggestions.mockResolvedValue({
        data: { canned_responses: ids.map(id => ({ id })) },
      });
    const rows = wrapper => wrapper.findAll('li').map(node => node.text());
    const highlighted = wrapper =>
      wrapper.find('li[aria-selected="true"]').text();

    beforeEach(() => {
      featureState.isEnabled = true;
      vi.clearAllMocks();
    });

    it('lists the suggested responses on top, marked, and keeps the full list below', async () => {
      suggest(3, 2);
      const wrapper = mountPicker({
        responses,
        conversation: conversationWith(1),
      });
      await flushPromises();

      expect(rows(wrapper)).toEqual([
        'CANNED_MGMT.SUGGESTED',
        expect.stringContaining('/shipping'),
        expect.stringContaining('/refund-eta'),
        'CANNED_MGMT.TABS.SHARED',
        expect.stringContaining('/greeting'),
        expect.stringContaining('/refund-eta'),
        expect.stringContaining('/shipping'),
      ]);
      expect(
        wrapper
          .findAll('li[role="option"]')
          .map(row => row.find('.i-ph-sparkle-fill').exists())
      ).toEqual([true, true, false, false, false]);
      expect(ConversationAPI.getSuggestions).toHaveBeenCalledWith(
        1,
        'canned_responses'
      );
      expect(useTrack).toHaveBeenCalledWith(
        'Captain: Canned response suggestions shown',
        { count: 2 }
      );
    });

    it('keeps the highlight on the first regular response when suggestions arrive late', async () => {
      suggest(3);
      const wrapper = mountPicker({
        responses,
        conversation: conversationWith(2),
      });
      expect(highlighted(wrapper)).toContain('/greeting');

      await flushPromises();

      expect(highlighted(wrapper)).toContain('/greeting');
    });

    it('reuses the suggestions until the conversation gets a new message', async () => {
      suggest(3);
      mountPicker({ responses, conversation: conversationWith(3) }).unmount();
      await flushPromises();

      const reopened = mountPicker({
        responses,
        conversation: conversationWith(3),
      });
      await flushPromises();

      expect(ConversationAPI.getSuggestions).toHaveBeenCalledTimes(1);
      expect(highlighted(reopened)).toContain('/shipping');

      mountPicker({ responses, conversation: conversationWith(3, 11) });
      expect(ConversationAPI.getSuggestions).toHaveBeenCalledTimes(2);
    });

    it('reports the position when a suggested response is picked', async () => {
      suggest(3, 2);
      const wrapper = mountPicker({
        responses,
        conversation: conversationWith(4),
      });
      await flushPromises();

      await wrapper.findAll('li[role="option"]')[1].trigger('click');
      await wrapper.findAll('li[role="option"]')[2].trigger('click');

      expect(wrapper.emitted('replace')).toEqual([
        ['Five to seven days', undefined, { suggested: true, position: 2 }],
        ['Hello there', undefined],
      ]);
    });

    it('hides the suggested group while searching and reports it once', async () => {
      suggest(3);
      const wrapper = mountPicker({
        responses,
        conversation: conversationWith(5),
      });
      await flushPromises();

      await wrapper.find('input').setValue('refund');

      expect(rows(wrapper)).toEqual([
        'CANNED_MGMT.TABS.SHARED',
        expect.stringContaining('/refund-eta'),
      ]);

      await wrapper.find('input').setValue('');

      expect(rows(wrapper)[0]).toBe('CANNED_MGMT.SUGGESTED');
      expect(useTrack).toHaveBeenCalledTimes(1);
    });

    it('shows the normal list when the request fails', async () => {
      ConversationAPI.getSuggestions.mockRejectedValue(new Error('failed'));
      const wrapper = mountPicker({
        responses,
        conversation: conversationWith(6),
      });
      await flushPromises();

      expect(rows(wrapper)[0]).toBe('CANNED_MGMT.TABS.SHARED');
      expect(useTrack).not.toHaveBeenCalled();
    });

    it('does not ask for suggestions when the feature is off', async () => {
      featureState.isEnabled = false;
      const wrapper = mountPicker({
        responses,
        conversation: conversationWith(7),
      });
      await flushPromises();

      expect(ConversationAPI.getSuggestions).not.toHaveBeenCalled();
      expect(rows(wrapper)[0]).toBe('CANNED_MGMT.TABS.SHARED');
    });

    it('does not ask for suggestions outside a conversation', async () => {
      mountPicker({ responses });
      await flushPromises();

      expect(ConversationAPI.getSuggestions).not.toHaveBeenCalled();
    });
  });

  it('marks a response that has files', () => {
    const marker = wrapper => listItem(wrapper).find('.i-lucide-paperclip');

    expect(marker(mountPicker({ files: [pdf] })).exists()).toBe(true);
    expect(marker(mountPicker({ files: [] })).exists()).toBe(false);
  });

  it('lists the files of the highlighted response under its preview', () => {
    const fileList = wrapper => wrapper.find('.prose + ul');

    expect(fileList(mountPicker({ files: [pdf] })).text()).toBe('guide.pdf');
    expect(fileList(mountPicker({ files: [] })).exists()).toBe(false);
  });

  it('greys out a file the channel blocks and says why', () => {
    const onLine = files =>
      mountPicker({
        files,
        attachmentChannel: { channelType: 'Channel::Line' },
      });
    const chips = onLine([pdf, image]).findAll('.prose + ul li');

    expect(chips.map(chip => chip.text())).toEqual(['chart.png', 'guide.pdf']);
    expect(chips[0].classes()).not.toContain('opacity-50');
    expect(chips[1].classes()).toContain('opacity-50');
    expect(chips[1].attributes('title')).toBe(
      'CANNED_MGMT.PREVIEW.CHANGES.FILE_BLOCKED'
    );
    expect(onLine([pdf]).find('.i-lucide-paperclip').exists()).toBe(false);
  });

  it('lists an image once when the text embeds it twice', () => {
    const wrapper = mountPicker({
      content: `See ${imageInText} and ${imageInText}`,
      files: [],
      attachmentChannel: { channelType: 'Channel::Line' },
    });

    expect(wrapper.find('.prose + ul').text()).toBe('chart.png');
  });

  it('shows an image the channel moves out of the text', () => {
    const wrapper = mountPicker({
      content: `See ${imageInText}`,
      files: [],
      attachmentChannel: { channelType: 'Channel::Line' },
    });

    expect(wrapper.find('.i-lucide-paperclip').exists()).toBe(true);
    expect(wrapper.find('.prose + ul').text()).toBe('chart.png');
  });

  it('shows no files when the editor does not attach them', () => {
    const wrapper = mountPicker({ files: [pdf], attachmentChannel: null });

    expect(wrapper.find('.prose + ul').exists()).toBe(false);
    expect(wrapper.find('.i-lucide-paperclip').exists()).toBe(false);
  });

  it.each(['', 'hello'])(
    'renders markup in variable values as text (search: "%s")',
    searchKey => {
      const wrapper = mountPicker({ searchKey, contactName: markup });

      const item = wrapper.find('.prose');
      expect(item.find('form').exists()).toBe(false);
      expect(item.find('input').exists()).toBe(false);
      expect(item.find('img').exists()).toBe(false);
      expect(item.text()).toContain(markup);
    }
  );
});
