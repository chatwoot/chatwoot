require 'rails_helper'

describe Vips do
  it 'does not decode TIFF images' do
    tiff = Vips::Image.black(2, 2).tiffsave_buffer

    expect { Vips::Image.new_from_buffer(tiff, '') }.to raise_error(Vips::Error)
  end

  it 'still decodes PNG images' do
    png = Vips::Image.black(2, 2).pngsave_buffer

    expect(Vips::Image.new_from_buffer(png, '').width).to eq(2)
  end
end
