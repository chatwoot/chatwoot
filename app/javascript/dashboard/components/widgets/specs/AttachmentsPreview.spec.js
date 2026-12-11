import { mount } from '@vue/test-utils';
import AttachmentsPreview from '../AttachmentsPreview.vue';

const editButtons = wrapper =>
  wrapper
    .findAll('button')
    .filter(button => button.find('.i-lucide-pencil').exists());

describe('AttachmentsPreview', () => {
  it('offers the editor only for images staged from a local file', () => {
    const wrapper = mount(AttachmentsPreview, {
      props: {
        attachments: [
          {
            resource: { name: 'photo.png', type: 'image/png', size: 10 },
            thumb: 'data:image/png;base64,cG5n',
          },
          // A canned response image is already uploaded and has only its URL.
          {
            resource: {
              filename: 'dashboard.png',
              content_type: 'image/png',
              signed_id: 'signed-image',
            },
            thumb:
              '/rails/active_storage/blobs/redirect/signed-image/dashboard.png',
          },
        ],
      },
    });

    expect(editButtons(wrapper)).toHaveLength(1);
  });
});
