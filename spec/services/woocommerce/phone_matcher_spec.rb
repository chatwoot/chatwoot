require 'rails_helper'

RSpec.describe WooCommerce::PhoneMatcher do
  it 'matches identical E.164 numbers' do
    expect(described_class.match?('+972552611696', '+972552611696')).to be(true)
  end

  it 'matches local and international forms of the same number' do
    expect(described_class.match?('+972552611696', '0552611696')).to be(true)
  end

  it 'does not match different numbers' do
    expect(described_class.match?('+972552611696', '0501111111')).to be(false)
  end

  it 'does not match distinct numbers that share an 8-digit suffix' do
    expect(described_class.match?('+15552611696', '0552611696')).to be(false)
  end

  it 'does not match blank values' do
    expect(described_class.match?('+972552611696', nil)).to be(false)
  end
end
