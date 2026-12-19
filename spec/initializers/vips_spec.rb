require 'rails_helper'

describe Vips do
  let(:image) { described_class::Image.black(2, 2) }

  it 'does not decode TIFF images' do
    expect { described_class::Image.new_from_buffer(image.tiffsave_buffer, '') }.to raise_error(Vips::Error)
  end

  it 'does not decode TIFF image files' do
    Tempfile.create(['image', '.tiff']) do |file|
      File.binwrite(file.path, image.tiffsave_buffer)

      expect { described_class::Image.new_from_file(file.path) }.to raise_error(Vips::Error)
    end
  end

  it 'still decodes PNG image files' do
    Tempfile.create(['image', '.png']) do |file|
      File.binwrite(file.path, image.pngsave_buffer)

      expect(described_class::Image.new_from_file(file.path).width).to eq(2)
    end
  end
end
