require 'rails_helper'

RSpec.describe Captain::Stripe::CustomerResolver do
  let(:options) { { api_key: 'token' } }
  let(:listed) { Stripe::Customer.construct_from(id: 'cus_listed', email: 'jane@example.com') }
  let(:searched) { Stripe::Customer.construct_from(id: 'cus_searched', email: 'Jane@Example.com') }
  let(:other) { Stripe::Customer.construct_from(id: 'cus_other', email: 'jane@example.com.evil.test') }

  def result
    described_class.new(email: 'jane@example.com', options: options).perform.map(&:id)
  end

  before do
    allow(Stripe::Customer).to receive(:list).with({ email: 'jane@example.com', limit: 100 }, options)
                                             .and_return(Stripe::ListObject.construct_from(data: [listed]))
  end

  it 'joins the list and search results and keeps only customers with the verified email' do
    allow(Stripe::Customer).to receive(:search).and_return(Stripe::ListObject.construct_from(data: [listed, searched, other]))

    expect(result).to eq(%w[cus_listed cus_searched])
  end

  it 'still finds the customer where Stripe Search is not offered' do
    allow(Stripe::Customer).to receive(:search).and_raise(Stripe::InvalidRequestError.new('Search is not supported', nil))

    expect(result).to eq(%w[cus_listed])
  end
end
