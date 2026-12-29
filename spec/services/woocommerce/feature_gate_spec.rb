require 'rails_helper'

RSpec.describe WooCommerce::FeatureGate do
  let(:account) { create(:account) }

  it 'is disabled when the account flag is off' do
    expect(described_class.enabled?(account: account)).to be(false)
  end

  it 'is enabled when the account flag is on' do
    account.enable_features!('woocommerce_integration')
    expect(described_class.enabled?(account: account)).to be(true)
  end
end
