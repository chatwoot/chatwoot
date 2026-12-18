require 'rails_helper'

# The initializer only defines its module when the New Relic agent is loaded, which the
# test environment does not do. The spec stubs the agent, swaps Current for a stand-in with
# the same thread_mattr_accessor writers, loads the file and runs its own to_prepare block,
# so the global Current is left alone.
# rubocop:disable RSpec/DescribeClass
describe 'New Relic user attributes initializer' do
  let(:initializer_path) { Rails.root.join('config/initializers/newrelic_user_attributes.rb') }
  let(:agent) { Module.new { def self.add_custom_attributes(_attributes); end } }
  let(:target) do
    Module.new do
      thread_mattr_accessor :user
      thread_mattr_accessor :account
    end
  end

  let!(:real_current) { Current }

  before do
    stub_const('NewRelic::Agent', agent)
    allow(agent).to receive(:add_custom_attributes)
    # Loading reopens this module, and stub_const removes it again after the example.
    stub_const('NewRelicUserAttributes', Module.new)
    stub_const('Current', target)
    prepare = nil
    allow(Rails.application.config).to receive(:to_prepare) { |&block| prepare = block }
    load initializer_path
    prepare.call
  end

  it 'prepends itself onto Current when the app prepares' do
    expect(target.singleton_class.ancestors).to include(NewRelicUserAttributes)
  end

  it 'relies on writers that Current really defines' do
    expect(real_current.singleton_class.method_defined?(:user=)).to be(true)
    expect(real_current.singleton_class.method_defined?(:account=)).to be(true)
  end

  it 'adds user_id and user_type for a User' do
    user = build_stubbed(:user)

    target.user = user

    expect(agent).to have_received(:add_custom_attributes).with(user_id: user.id, user_type: 'User')
    expect(target.user).to eq(user)
  end

  it 'adds user_id and user_type for an AgentBot' do
    agent_bot = build_stubbed(:agent_bot)

    target.user = agent_bot

    expect(agent).to have_received(:add_custom_attributes).with(user_id: agent_bot.id, user_type: 'AgentBot')
  end

  it 'adds account_id for an Account' do
    account = build_stubbed(:account)

    target.account = account

    expect(agent).to have_received(:add_custom_attributes).with(account_id: account.id)
    expect(target.account).to eq(account)
  end

  it 'adds nothing when the user or account is cleared' do
    target.user = nil
    target.account = nil

    expect(agent).not_to have_received(:add_custom_attributes)
  end

  context 'when the agent raises' do
    before do
      allow(agent).to receive(:add_custom_attributes).and_raise(StandardError, 'agent down')
      allow(Rails.logger).to receive(:warn)
    end

    it 'logs a warning and still records the user and account' do
      user = build_stubbed(:user)
      account = build_stubbed(:account)

      expect { target.user = user }.not_to raise_error
      expect { target.account = account }.not_to raise_error

      expect(target.user).to eq(user)
      expect(target.account).to eq(account)
      expect(Rails.logger).to have_received(:warn).with('NewRelicUserAttributes: StandardError: agent down').twice
    end
  end
end
# rubocop:enable RSpec/DescribeClass
