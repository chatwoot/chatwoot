import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import { createStore } from 'vuex';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import { domPurifyConfig } from 'shared/helpers/HTMLSanitizer';
import CannedResponse from '../CannedResponse.vue';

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
      provide: { attachmentChannel: ref(attachmentChannel) },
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

  it.each(['', 'تلفن'])(
    'keeps a phone number in order when the search is "%s"',
    searchKey => {
      const wrapper = mountPicker({
        searchKey,
        content: '021 8877 6655 تلفن',
      });

      expect(listItem(wrapper).text()).toContain(
        '\u2066\u202d021 8877 6655\u202c\u2069 تلفن'
      );
    }
  );

  it('shows the preview in the direction of the text with its variables', () => {
    const direction = contactName =>
      mountPicker({ contactName, content: '{{contact.name}}!' })
        .find('.prose-bubble')
        .attributes('dir');

    expect(direction('ساناز')).toBe('rtl');
    expect(direction('Jane Doe')).toBe('ltr');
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
