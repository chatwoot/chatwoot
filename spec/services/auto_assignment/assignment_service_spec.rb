require 'rails_helper'

RSpec.describe AutoAssignment::AssignmentService do
  let(:account) { create(:account) }
  let(:assignment_policy) { create(:assignment_policy, account: account, enabled: true) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
  let(:service) { described_class.new(inbox: inbox) }
  let(:agent) { create(:user, account: account, role: :agent, availability: :online) }
  let(:agent2) { create(:user, account: account, role: :agent, availability: :online) }
  let(:conversation) { create(:conversation, inbox: inbox, assignee: nil) }

  before do
    # Enable assignment_v2 feature for the account (basic assignment features)
    account.enable_features('assignment_v2')
    account.save!
    # Link inbox to assignment policy
    create(:inbox_assignment_policy, inbox: inbox, assignment_policy: assignment_policy)
    create(:inbox_member, inbox: inbox, user: agent)
  end

  describe '#perform_bulk_assignment' do
    context 'when auto assignment is enabled' do
      let(:rate_limiter) { instance_double(AutoAssignment::RateLimiter) }

      before do
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ agent.id.to_s => 'online' })

        # Mock RoundRobinSelector to return the agent
        round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
        allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
        allow(round_robin_selector).to receive(:select_agent).and_return(agent)

        # Mock RateLimiter to allow all assignments by default
        allow(AutoAssignment::RateLimiter).to receive(:new).and_return(rate_limiter)
        allow(rate_limiter).to receive(:within_limit?).and_return(true)
        allow(rate_limiter).to receive(:track_assignment)
      end

      it 'assigns conversations to available agents' do
        # Create conversation and ensure it's unassigned
        conv = create(:conversation, inbox: inbox, status: 'open')
        conv.update!(assignee_id: nil)

        assigned_count = service.perform_bulk_assignment(limit: 1)

        expect(assigned_count).to eq(1)
        expect(conv.reload.assignee).to eq(agent)
      end

      it 'returns 0 when no agents are online' do
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})

        assigned_count = service.perform_bulk_assignment(limit: 1)

        expect(assigned_count).to eq(0)
        expect(conversation.reload.assignee).to be_nil
      end

      it 'short-circuits without iterating conversations when no agents are online' do
        3.times do
          conv = create(:conversation, inbox: inbox, status: 'open')
          conv.update!(assignee_id: nil)
        end
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})

        expect(service).not_to receive(:perform_for_conversation)

        assigned_count = service.perform_bulk_assignment(limit: 10)
        expect(assigned_count).to eq(0)
      end

      it 'respects the limit parameter' do
        3.times do
          conv = create(:conversation, inbox: inbox, status: 'open')
          conv.update!(assignee_id: nil)
        end

        assigned_count = service.perform_bulk_assignment(limit: 2)

        expect(assigned_count).to eq(2)
        expect(inbox.conversations.unassigned.count).to eq(1)
      end

      it 'only assigns open conversations' do
        conversation # ensure it exists
        conversation.update!(assignee_id: nil)
        resolved_conversation = create(:conversation, inbox: inbox, status: 'resolved')
        resolved_conversation.update!(assignee_id: nil)

        service.perform_bulk_assignment(limit: 10)

        expect(conversation.reload.assignee).to eq(agent)
        expect(resolved_conversation.reload.assignee).to be_nil
      end

      it 'does not reassign already assigned conversations' do
        conversation # ensure it exists
        conversation.update!(assignee_id: nil)
        assigned_conversation = create(:conversation, inbox: inbox, assignee: agent)
        unassigned_conversation = create(:conversation, inbox: inbox, status: 'open')
        unassigned_conversation.update!(assignee_id: nil)

        assigned_count = service.perform_bulk_assignment(limit: 10)

        expect(assigned_count).to eq(2) # conversation + unassigned_conversation
        expect(assigned_conversation.reload.assignee).to eq(agent)
        expect(unassigned_conversation.reload.assignee).to eq(agent)
      end

      it 'does not reassign conversations owned by an agent bot' do
        agent_bot = create(:agent_bot, account: account)
        agent_bot_conversation = create(:conversation, inbox: inbox, status: 'open', ai_assignee: agent_bot)
        allow(service).to receive(:unassigned_conversations).and_return([agent_bot_conversation])

        assigned_count = service.perform_bulk_assignment(limit: 1)

        expect(assigned_count).to eq(0)
        expect(agent_bot_conversation.reload.ai_assignee).to eq(agent_bot)
        expect(agent_bot_conversation.assignee).to be_nil
      end

      it 'dispatches assignee changed event' do
        conversation # ensure it exists
        conversation.update!(assignee_id: nil)

        # The conversation model also dispatches a conversation.updated event
        allow(Rails.configuration.dispatcher).to receive(:dispatch)
        expect(Rails.configuration.dispatcher).to receive(:dispatch).with(
          Events::Types::ASSIGNEE_CHANGED,
          anything,
          hash_including(conversation: conversation, user: agent)
        )

        service.perform_bulk_assignment(limit: 1)
      end

      it 'delivers automatic provenance through both assignment broadcasts' do
        conversation.update!(assignee_id: nil)
        clear_enqueued_jobs
        broadcasts = []
        allow(ActionCable.server).to receive(:broadcast) do |_recipient, payload|
          broadcasts << payload[:data] if payload[:event] == Events::Types::ASSIGNEE_CHANGED
        end

        perform_enqueued_jobs(only: ActionCableBroadcastJob) { service.perform_bulk_assignment(limit: 1) }

        expect(conversation.reload.assignee_id).to eq(agent.id)
        expect(broadcasts).not_to be_empty
        expect(broadcasts).to all(include(assignment: include(automatic: true, assignee_id: agent.id)))
      end
    end

    context 'when auto assignment is disabled' do
      before { assignment_policy.update!(enabled: false) }

      it 'returns 0 without processing' do
        assigned_count = service.perform_bulk_assignment(limit: 10)

        expect(assigned_count).to eq(0)
        expect(conversation.reload.assignee).to be_nil
      end
    end

    context 'with conversation priority' do
      let(:rate_limiter) { instance_double(AutoAssignment::RateLimiter) }

      before do
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ agent.id.to_s => 'online' })

        # Mock RoundRobinSelector to return the agent
        round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
        allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
        allow(round_robin_selector).to receive(:select_agent).and_return(agent)

        # Mock RateLimiter to allow all assignments by default
        allow(AutoAssignment::RateLimiter).to receive(:new).and_return(rate_limiter)
        allow(rate_limiter).to receive(:within_limit?).and_return(true)
        allow(rate_limiter).to receive(:track_assignment)
      end

      context 'when priority is longest_waiting' do
        before do
          allow(inbox).to receive(:auto_assignment_config).and_return({ 'conversation_priority' => 'longest_waiting' })
        end

        it 'assigns conversations with oldest last_activity_at first' do
          old_conversation = create(:conversation,
                                    inbox: inbox,
                                    status: 'open',
                                    created_at: 2.hours.ago,
                                    last_activity_at: 2.hours.ago)
          old_conversation.update!(assignee_id: nil)
          new_conversation = create(:conversation,
                                    inbox: inbox,
                                    status: 'open',
                                    created_at: 1.hour.ago,
                                    last_activity_at: 1.hour.ago)
          new_conversation.update!(assignee_id: nil)

          service.perform_bulk_assignment(limit: 1)

          expect(old_conversation.reload.assignee).to eq(agent)
          expect(new_conversation.reload.assignee).to be_nil
        end
      end

      context 'when priority is default' do
        it 'assigns conversations by created_at' do
          old_conversation = create(:conversation, inbox: inbox, status: 'open', created_at: 2.hours.ago)
          old_conversation.update!(assignee_id: nil)
          new_conversation = create(:conversation, inbox: inbox, status: 'open', created_at: 1.hour.ago)
          new_conversation.update!(assignee_id: nil)

          service.perform_bulk_assignment(limit: 1)

          expect(old_conversation.reload.assignee).to eq(agent)
          expect(new_conversation.reload.assignee).to be_nil
        end
      end
    end

    context 'with age-based exclusion' do
      let(:rate_limiter) { instance_double(AutoAssignment::RateLimiter) }

      before do
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ agent.id.to_s => 'online' })

        round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
        allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
        allow(round_robin_selector).to receive(:select_agent).and_return(agent)

        allow(AutoAssignment::RateLimiter).to receive(:new).and_return(rate_limiter)
        allow(rate_limiter).to receive(:within_limit?).and_return(true)
        allow(rate_limiter).to receive(:track_assignment)
      end

      it 'skips conversations inactive beyond the policy threshold' do
        assignment_policy.update!(exclude_older_than_hours: 24)
        old_conversation = create(:conversation, inbox: inbox, assignee: nil, last_activity_at: 25.hours.ago)
        recent_conversation = create(:conversation, inbox: inbox, assignee: nil, last_activity_at: 1.hour.ago)

        assigned_count = service.perform_bulk_assignment(limit: 10)

        expect(assigned_count).to eq(1)
        expect(old_conversation.reload.assignee).to be_nil
        expect(recent_conversation.reload.assignee).to eq(agent)
      end

      it 'assigns reopened conversations created long ago but recently active' do
        assignment_policy.update!(exclude_older_than_hours: 24)
        reopened_conversation = create(:conversation, inbox: inbox, assignee: nil,
                                                      created_at: 30.days.ago, last_activity_at: 1.hour.ago)

        assigned_count = service.perform_bulk_assignment(limit: 10)

        expect(assigned_count).to eq(1)
        expect(reopened_conversation.reload.assignee).to eq(agent)
      end

      it 'assigns conversations regardless of age when threshold is nil' do
        assignment_policy.update!(exclude_older_than_hours: nil)
        old_conversation = create(:conversation, inbox: inbox, assignee: nil, last_activity_at: 30.days.ago)

        assigned_count = service.perform_bulk_assignment(limit: 10)

        expect(assigned_count).to eq(1)
        expect(old_conversation.reload.assignee).to eq(agent)
      end

      context 'when the inbox has no assignment policy' do
        before do
          inbox.inbox_assignment_policy.destroy!
          inbox.reload
        end

        it 'falls back to the default threshold and skips stale conversations' do
          stale_conversation = create(:conversation, inbox: inbox, assignee: nil, last_activity_at: 8.days.ago)
          recent_conversation = create(:conversation, inbox: inbox, assignee: nil, last_activity_at: 6.days.ago)

          assigned_count = service.perform_bulk_assignment(limit: 10)

          expect(assigned_count).to eq(1)
          expect(stale_conversation.reload.assignee).to be_nil
          expect(recent_conversation.reload.assignee).to eq(agent)
        end
      end
    end

    context 'with fair distribution' do
      before do
        create(:inbox_member, inbox: inbox, user: agent2)
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({
                                                                                 agent.id.to_s => 'online',
                                                                                 agent2.id.to_s => 'online'
                                                                               })
      end

      context 'when fair distribution is enabled' do
        before do
          allow(inbox).to receive(:auto_assignment_config).and_return({
                                                                        'fair_distribution_limit' => 2,
                                                                        'fair_distribution_window' => 3600
                                                                      })
        end

        it 'respects the assignment limit per agent' do
          # Mock RoundRobinSelector to select agent2
          round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
          allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
          allow(round_robin_selector).to receive(:select_agent).and_return(agent2)

          # Mock agent1 at limit, agent2 not at limit
          agent1_limiter = instance_double(AutoAssignment::RateLimiter)
          agent2_limiter = instance_double(AutoAssignment::RateLimiter)

          allow(AutoAssignment::RateLimiter).to receive(:new).with(inbox: inbox, agent: agent).and_return(agent1_limiter)
          allow(AutoAssignment::RateLimiter).to receive(:new).with(inbox: inbox, agent: agent2).and_return(agent2_limiter)

          allow(agent1_limiter).to receive(:within_limit?).and_return(false)
          allow(agent2_limiter).to receive(:within_limit?).and_return(true)
          allow(agent2_limiter).to receive(:track_assignment)

          unassigned_conversation = create(:conversation, inbox: inbox, status: 'open')
          unassigned_conversation.update!(assignee_id: nil)

          service.perform_bulk_assignment(limit: 1)

          expect(unassigned_conversation.reload.assignee).to eq(agent2)
        end

        it 'tracks assignments in Redis' do
          conversation # ensure it exists
          conversation.update!(assignee_id: nil)

          # Mock RoundRobinSelector
          round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
          allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
          allow(round_robin_selector).to receive(:select_agent).and_return(agent)

          limiter = instance_double(AutoAssignment::RateLimiter)
          allow(AutoAssignment::RateLimiter).to receive(:new).and_return(limiter)
          allow(limiter).to receive(:within_limit?).and_return(true)
          expect(limiter).to receive(:track_assignment)

          service.perform_bulk_assignment(limit: 1)
        end

        it 'allows assignments after window expires' do
          # Mock RoundRobinSelector
          round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
          allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
          allow(round_robin_selector).to receive(:select_agent).and_return(agent, agent2)

          # Mock RateLimiter to allow all
          limiter = instance_double(AutoAssignment::RateLimiter)
          allow(AutoAssignment::RateLimiter).to receive(:new).and_return(limiter)
          allow(limiter).to receive(:within_limit?).and_return(true)
          allow(limiter).to receive(:track_assignment)

          # Simulate time passing for rate limit window
          freeze_time do
            2.times do
              conversation_new = create(:conversation, inbox: inbox, status: 'open')
              conversation_new.update!(assignee_id: nil)
              service.perform_bulk_assignment(limit: 1)
              expect(conversation_new.reload.assignee).not_to be_nil
            end
          end

          # Move forward past the window
          travel_to(2.hours.from_now) do
            new_conversation = create(:conversation, inbox: inbox, status: 'open')
            new_conversation.update!(assignee_id: nil)
            service.perform_bulk_assignment(limit: 1)
            expect(new_conversation.reload.assignee).not_to be_nil
          end
        end
      end

      context 'when fair distribution is disabled' do
        it 'assigns without rate limiting' do
          5.times do
            conv = create(:conversation, inbox: inbox, status: 'open')
            conv.update!(assignee_id: nil)
          end

          # Mock RoundRobinSelector
          round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
          allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
          allow(round_robin_selector).to receive(:select_agent).and_return(agent)

          # Mock RateLimiter to allow all
          limiter = instance_double(AutoAssignment::RateLimiter)
          allow(AutoAssignment::RateLimiter).to receive(:new).and_return(limiter)
          allow(limiter).to receive(:within_limit?).and_return(true)
          allow(limiter).to receive(:track_assignment)

          assigned_count = service.perform_bulk_assignment(limit: 5)
          expect(assigned_count).to eq(5)
        end
      end

      context 'with round robin assignment' do
        it 'distributes conversations evenly among agents' do
          conversations = Array.new(4) { create(:conversation, inbox: inbox, assignee: nil) }

          service.perform_bulk_assignment(limit: 4)

          agent1_count = conversations.count { |c| c.reload.assignee == agent }
          agent2_count = conversations.count { |c| c.reload.assignee == agent2 }

          # Should be distributed evenly (2 each) or close to even (3 and 1)
          expect([agent1_count, agent2_count].sort).to eq([2, 2]).or(eq([1, 3]))
        end
      end
    end

    context 'with team assignments' do
      let(:team) { create(:team, account: account, allow_auto_assign: true) }
      let(:team_member) { create(:user, account: account, role: :agent, availability: :online) }
      let(:rate_limiter) { instance_double(AutoAssignment::RateLimiter) }

      before do
        create(:team_member, team: team, user: team_member)
        create(:inbox_member, inbox: inbox, user: team_member)

        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({ team_member.id.to_s => 'online' })

        allow(AutoAssignment::RateLimiter).to receive(:new).and_return(rate_limiter)
        allow(rate_limiter).to receive(:within_limit?).and_return(true)
        allow(rate_limiter).to receive(:track_assignment)

        round_robin_selector = instance_double(AutoAssignment::RoundRobinSelector)
        allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(round_robin_selector)
        allow(round_robin_selector).to receive(:select_agent).and_return(team_member)
      end

      it 'assigns conversation with team to team member' do
        conversation_with_team = create(:conversation, inbox: inbox, team: team, assignee: nil)

        service.perform_bulk_assignment(limit: 1)

        expect(conversation_with_team.reload.assignee).to eq(team_member)
      end

      it 'skips assignment when team has allow_auto_assign false' do
        team.update!(allow_auto_assign: false)
        conversation_with_team = create(:conversation, inbox: inbox, team: team, assignee: nil)

        service.perform_bulk_assignment(limit: 1)

        expect(conversation_with_team.reload.assignee).to be_nil
      end

      it 'skips assignment when no team members are available' do
        allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})
        conversation_with_team = create(:conversation, inbox: inbox, team: team, assignee: nil)

        service.perform_bulk_assignment(limit: 1)

        expect(conversation_with_team.reload.assignee).to be_nil
      end

      it 'assigns a conversation without a team queued behind a team with no online member in the inbox' do
        other_team = create(:team, account: account, allow_auto_assign: true)
        outsider = create(:user, account: account, role: :agent, availability: :online)
        create(:team_member, team: other_team, user: outsider)
        allow(OnlineStatusTracker).to receive(:get_available_users)
          .and_return({ team_member.id.to_s => 'online', outsider.id.to_s => 'online' })
        other_team_conversation = create(:conversation, inbox: inbox, team: other_team, assignee: nil,
                                                        created_at: 2.hours.ago, last_activity_at: 2.hours.ago)
        teamless_conversation = create(:conversation, inbox: inbox, assignee: nil,
                                                      created_at: 1.hour.ago, last_activity_at: 1.hour.ago)

        expect(service.perform_bulk_assignment(limit: 1)).to eq(1)

        expect(teamless_conversation.reload.assignee).to eq(team_member)
        expect(other_team_conversation.reload.assignee).to be_nil
      end

      it 'assigns a conversation without a team queued behind a team that does not allow auto assignment' do
        team.update!(allow_auto_assign: false)
        team_conversation = create(:conversation, inbox: inbox, team: team, assignee: nil,
                                                  created_at: 2.hours.ago, last_activity_at: 2.hours.ago)
        teamless_conversation = create(:conversation, inbox: inbox, assignee: nil,
                                                      created_at: 1.hour.ago, last_activity_at: 1.hour.ago)

        expect(service.perform_bulk_assignment(limit: 1)).to eq(1)

        expect(teamless_conversation.reload.assignee).to eq(team_member)
        expect(team_conversation.reload.assignee).to be_nil
      end

      shared_context 'with agents of limited room' do
        let(:selector) { instance_double(AutoAssignment::RoundRobinSelector) }
        let(:team_member_room) { 1 }
        let(:agent_room) { 100 }

        before do
          allow(OnlineStatusTracker).to receive(:get_available_users)
            .and_return({ team_member.id.to_s => 'online', agent.id.to_s => 'online' })
          allow(AutoAssignment::RoundRobinSelector).to receive(:new).and_return(selector)
          allow(selector).to receive(:select_agent) { |agents| agents.first.user }
          room = { team_member => team_member_room, agent => agent_room }
          allow(AutoAssignment::RateLimiter).to receive(:new) do |inbox:, agent:|
            instance_double(AutoAssignment::RateLimiter, track_assignment: nil,
                                                         within_limit?: inbox.conversations.where(assignee: agent).count < room[agent])
          end
        end

        def create_unassigned(count, hours_ago: 10, **attributes)
          Array.new(count) do |index|
            create(:conversation, inbox: inbox, assignee: nil, created_at: (count - index + hours_ago).hours.ago,
                                  last_activity_at: (count - index + hours_ago).hours.ago, **attributes)
          end
        end

        def create_teamless_conversation
          create(:conversation, inbox: inbox, assignee: nil, created_at: 1.hour.ago, last_activity_at: 1.hour.ago)
        end
      end

      context 'when the members of a team are at the fair distribution limit' do
        include_context 'with agents of limited room'
        let(:team_member_room) { 0 }

        it 'assigns a conversation without a team queued behind the team' do
          team_conversation = create_unassigned(1, team: team).first
          teamless_conversation = create_teamless_conversation

          expect(service.perform_bulk_assignment(limit: 1)).to eq(1)

          expect(teamless_conversation.reload.assignee).to eq(agent)
          expect(team_conversation.reload.assignee).to be_nil
        end

        it 'looks for an agent once for the team however many of its conversations queue up' do
          team_conversations = create_unassigned(5, team: team)
          teamless_conversation = create_teamless_conversation

          expect(service).to receive(:find_available_agent).twice.and_call_original

          expect(service.perform_bulk_assignment(limit: 3)).to eq(1)

          expect(teamless_conversation.reload.assignee).to eq(agent)
          expect(team_conversations.map { |conversation| conversation.reload.assignee }).to all(be_nil)
        end
      end

      context 'when no agent in the inbox has room' do
        include_context 'with agents of limited room'
        let(:team_member_room) { 0 }
        let(:agent_room) { 0 }

        it 'ends the run at the first conversation without a team' do
          create_unassigned(3)
          create_unassigned(2, team: team)

          expect(service).to receive(:find_available_agent).once.and_call_original
          expect(service).to receive(:unassigned_conversations).once.and_call_original

          expect(service.perform_bulk_assignment(limit: 5)).to eq(0)
        end
      end

      context 'when a team member has one free slot' do
        include_context 'with agents of limited room'

        it 'assigns conversations behind a team whose only member has one free slot' do
          team_conversations = create_unassigned(3, team: team)
          teamless_conversation = create_teamless_conversation

          expect(service.perform_bulk_assignment(limit: 2)).to eq(2)

          expect(team_conversations.count { |conversation| conversation.reload.assignee == team_member }).to eq(1)
          expect(teamless_conversation.reload.assignee).to eq(agent)
        end

        it 'sizes each batch to what the run may still assign' do
          create_unassigned(3, team: team, hours_ago: 20)
          teamless_conversations = create_unassigned(2)
          expect(service).to receive(:unassigned_conversations).with(3).ordered.and_call_original
          expect(service).to receive(:unassigned_conversations).with(2).ordered.and_call_original

          expect(service.perform_bulk_assignment(limit: 3)).to eq(3)

          expect(teamless_conversations.map { |conversation| conversation.reload.assignee }).to all(eq(agent))
        end

        it 'stops after one batch when it comes back short' do
          create_unassigned(1, team: team)
          create_unassigned(1)
          expect(service).to receive(:unassigned_conversations).once.and_call_original

          expect(service.perform_bulk_assignment(limit: 10)).to eq(2)
        end

        it 'stops when a batch neither assigns a conversation nor exhausts a team' do
          allow(service).to receive(:assignable?).and_return(false)
          create_unassigned(3)
          expect(service).to receive(:unassigned_conversations).once.and_call_original

          expect(service.perform_bulk_assignment(limit: 3)).to eq(0)
        end

        it 'keeps a team open when one of its conversations is not assignable' do
          first, second = create_unassigned(2, team: team)
          allow(service).to receive(:assignable?) { |conversation| conversation != first }

          expect(service.perform_bulk_assignment(limit: 2)).to eq(1)

          expect(second.reload.assignee).to eq(team_member)
        end

        it 'keeps a team open when another run claims one of its conversations first' do
          first, second = create_unassigned(2, team: team)
          allow(service).to receive(:claim_and_assign).and_wrap_original do |original, conversation, agent|
            conversation == first ? false : original.call(conversation, agent)
          end

          expect(service.perform_bulk_assignment(limit: 2)).to eq(1)

          expect(second.reload.assignee).to eq(team_member)
        end
      end
    end
  end
end
