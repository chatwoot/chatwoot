# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Captain::AssistantPolicy, type: :policy do
  subject(:assistant_policy) { described_class }

  let(:account) { create(:account) }
  let(:administrator) { create(:user, :administrator, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:administrator_context) { { user: administrator, account: account, account_user: account.account_users.first } }
  let(:agent_context) { { user: agent, account: account, account_user: account.account_users.first } }

  permissions :index?, :show?, :playground?, :metrics?, :faq_stats? do
    context 'when administrator' do
      it { expect(assistant_policy).to permit(administrator_context, assistant) }
    end

    context 'when agent' do
      it { expect(assistant_policy).to permit(agent_context, assistant) }
    end
  end

  permissions :playground? do
    let(:custom_role) { create(:custom_role, account: account, permissions: ['report_manage']) }
    let(:custom_role_agent_account_user) do
      account_user = agent.account_users.find_by!(account: account)
      account_user.update!(custom_role: custom_role)
      account_user
    end
    let(:custom_role_agent_context) { { user: agent, account: account, account_user: custom_role_agent_account_user } }

    context 'when agent has a custom role' do
      it { expect(assistant_policy).not_to permit(custom_role_agent_context, assistant) }
    end
  end

  permissions :tools? do
    context 'when Captain V2 is disabled' do
      context 'when administrator' do
        it { expect(assistant_policy).to permit(administrator_context, assistant) }
      end

      context 'when agent' do
        it { expect(assistant_policy).not_to permit(agent_context, assistant) }
      end
    end

    context 'when Captain V2 is enabled' do
      before do
        account.enable_features!('captain_integration')
      end

      context 'when administrator' do
        it { expect(assistant_policy).to permit(administrator_context, assistant) }
      end

      context 'when agent' do
        it { expect(assistant_policy).to permit(agent_context, assistant) }
      end
    end
  end

  permissions :create?, :update?, :destroy?, :sync?, :drilldown? do
    context 'when administrator' do
      it { expect(assistant_policy).to permit(administrator_context, assistant) }
    end

    context 'when agent' do
      it { expect(assistant_policy).not_to permit(agent_context, assistant) }
    end
  end
end
