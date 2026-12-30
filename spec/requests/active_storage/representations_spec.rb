require 'rails_helper'

RSpec.describe '/rails/active_storage/representations', type: :request do
  let(:variation_key) { ActiveStorage::Variation.encode(resize_to_fill: [250, nil]) }

  def upload(content_type, filename)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new('image-bytes'), filename: filename, content_type: content_type, identify: false)
  end

  %w[image/avif image/heic image/heif image/tiff].each do |content_type|
    context "with a previously issued #{content_type} representation url" do
      let(:blob) { upload(content_type, 'photo') }

      before do
        digest = ActiveStorage::Variation.wrap(variation_key).default_to(format: :png).digest
        record = blob.variant_records.create!(variation_digest: digest)
        record.image.attach(io: Rails.root.join('spec/assets/sample.png').open, filename: 'photo.png', content_type: 'image/png')
      end

      it 'has a stored variant matching the issued url' do
        expect(blob.variant_records.find_by(variation_digest: ActiveStorage::Variation.wrap(variation_key).default_to(format: :png).digest)
                   .image).to be_attached
      end

      it 'returns not found from the redirect route' do
        get rails_blob_representation_path(blob.signed_id, variation_key, blob.filename)

        expect(response).to have_http_status(:not_found)
      end

      it 'returns not found from the proxy route' do
        get rails_blob_representation_proxy_path(blob.signed_id, variation_key, blob.filename)

        expect(response).to have_http_status(:not_found)
      end

      it 'keeps the original downloadable' do
        get rails_blob_path(blob)

        expect(response).to have_http_status(:redirect)
      end
    end
  end

  it 'still serves representations of supported images' do
    blob = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join('spec/assets/sample.png').open, filename: 'sample.png',
                                                  content_type: 'image/png')

    get rails_blob_representation_path(blob.signed_id, variation_key, blob.filename)

    expect(response).to have_http_status(:redirect)
  end
end
