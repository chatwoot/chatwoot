require 'rails_helper'

RSpec.describe WooCommerce::StoreUrl do
  it 'strips a trailing slash and keeps a subdirectory' do
    expect(described_class.normalize('https://example.com/shop/')).to eq('https://example.com/shop')
  end

  it 'accepts HTTPS production URLs' do
    expect(described_class.valid?('https://buyshop.co.il')).to be(true)
  end

  it 'rejects HTTP production URLs' do
    expect(described_class.valid?('http://buyshop.co.il')).to be(false)
  end

  it 'allows HTTP localhost URLs' do
    expect(described_class.valid?('http://localhost:8080')).to be(true)
  end

  it 'rejects non-http schemes' do
    expect(described_class.valid?('ftp://buyshop.co.il')).to be(false)
  end
end
