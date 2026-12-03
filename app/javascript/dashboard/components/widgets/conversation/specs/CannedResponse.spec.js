import { mount } from '@vue/test-utils';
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

const mountPicker = ({
  searchKey = '',
  contactName = 'Jane Doe',
  cannedFilesChannel = { channelType: 'Channel::WebWidget' },
  content = 'Hello {{contact.name}}, thanks for writing in.',
  files,
} = {}) => {
  const store = createStore({
    getters: {
      getCannedResponses: () => [
        {
          id: 1,
          short_code: 'greet',
          content,
          files,
        },
      ],
      getUIFlags: () => ({ fetchingList: false }),
      'accounts/isRTL': () => false,
    },
    actions: { getCannedResponse: () => {} },
  });

  return mount(CannedResponse, {
    props: {
      searchKey,
      cannedFilesChannel,
      variables: { 'contact.name': contactName },
    },
    global: {
      plugins: [store, [VueDOMPurifyHTML, domPurifyConfig]],
      stubs: { teleport: true },
    },
  });
};

const listItem = wrapper => wrapper.find('li');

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

  it('shows only the files the channel can take', () => {
    const onLine = files =>
      mountPicker({
        files,
        cannedFilesChannel: { channelType: 'Channel::Line' },
      });

    expect(onLine([pdf, image]).find('.prose + ul').text()).toBe('chart.png');
    expect(onLine([pdf]).find('.prose + ul').exists()).toBe(false);
    expect(onLine([pdf]).find('.i-lucide-paperclip').exists()).toBe(false);
  });

  it('shows an image the channel moves out of the text', () => {
    const wrapper = mountPicker({
      content:
        'See ![](http://localhost:3000/rails/active_storage/blobs/redirect/signed-image/chart.png)',
      files: [],
      cannedFilesChannel: { channelType: 'Channel::Line' },
    });

    expect(wrapper.find('.i-lucide-paperclip').exists()).toBe(true);
    expect(wrapper.find('.prose + ul').text()).toBe('chart.png');
  });

  it('shows no files when the editor does not attach them', () => {
    const wrapper = mountPicker({ files: [pdf], cannedFilesChannel: null });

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
