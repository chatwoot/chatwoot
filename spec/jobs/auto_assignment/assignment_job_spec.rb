require 'rails_helper'

RSpec.describe AutoAssignment::AssignmentJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
  let(:agent) { create(:user, account: account, role: :agent, availability: :online) }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
  end

  describe '#perform' do
    context 'when inbox exists' do
      context 'when auto assignment is enabled' do
        it 'calls the assignment service' do
          service = instance_double(AutoAssignment::AssignmentService, locked_conversation_ids: [])
          allow(AutoAssignment::AssignmentService).to receive(:new).with(inbox: inbox).and_return(service)
          expect(service).to receive(:perform_bulk_assignment).with(limit: 100).and_return(5)

          described_class.new.perform(inbox_id: inbox.id)
        end

        it 'logs the assignment count' do
          service = instance_double(AutoAssignment::AssignmentService, locked_conversation_ids: [])
          allow(AutoAssignment::AssignmentService).to receive(:new).and_return(service)
          allow(service).to receive(:perform_bulk_assignment).and_return(3)
          allow(Rails.logger).to receive(:info)

          described_class.new.perform(inbox_id: inbox.id)

          expect(Rails.logger).to have_received(:info).with("Assigned 3 conversations for inbox #{inbox.id}")
        end

        it 'uses custom bulk limit from environment' do
          allow(ENV).to receive(:fetch).with('AUTO_ASSIGNMENT_BULK_LIMIT', 100).and_return('50')

          service = instance_double(AutoAssignment::AssignmentService, locked_conversation_ids: [])
          allow(AutoAssignment::AssignmentService).to receive(:new).with(inbox: inbox).and_return(service)
          expect(service).to receive(:perform_bulk_assignment).with(limit: 50).and_return(2)

          described_class.new.perform(inbox_id: inbox.id)
        end
      end

      context 'when auto assignment is disabled' do
        before { inbox.update!(enable_auto_assignment: false) }

        it 'calls the service which handles the disabled state' do
          service = instance_double(AutoAssignment::AssignmentService, skipped: { assignment_disabled: [] }, locked_conversation_ids: [])
          allow(AutoAssignment::AssignmentService).to receive(:new).with(inbox: inbox).and_return(service)
          expect(service).to receive(:perform_bulk_assignment).with(limit: 100).and_return(0)

          described_class.new.perform(inbox_id: inbox.id)
        end
      end
    end

    context 'when nothing was assigned' do
      let(:key) { format(Redis::Alfred::AUTO_ASSIGNMENT_IN_FLIGHT_KEY, inbox_id: inbox.id) }

      def stub_service(skipped)
        service = instance_double(AutoAssignment::AssignmentService, perform_bulk_assignment: 0, skipped: skipped,
                                                                     locked_conversation_ids: skipped.fetch(:row_locked, []))
        allow(AutoAssignment::AssignmentService).to receive(:new).and_return(service)
      end

      after { Redis::Alfred.delete(key) }

      it 'logs the run-level reason' do
        stub_service({ no_available_agents: [] })
        allow(Rails.logger).to receive(:info)

        described_class.new.perform(inbox_id: inbox.id)

        expect(Rails.logger).to have_received(:info).with("Assigned 0 conversations for inbox #{inbox.id} (no_available_agents)")
      end

      it 'logs the conversations skipped for a locked row' do
        stub_service({ row_locked: [42, 43], no_eligible_agent: [44] })
        allow(Rails.logger).to receive(:info)

        described_class.new.perform(inbox_id: inbox.id)

        expect(Rails.logger).to have_received(:info)
          .with("Assigned 0 conversations for inbox #{inbox.id} (row_locked: 42, 43; no_eligible_agent: 44)")
      end

      it 're-enqueues the inbox after releasing its own in-flight marker when a row was locked' do
        stub_service({ row_locked: [42] })
        Redis::Alfred.set(key, 'own-token', ex: 300)

        freeze_time do
          expect { described_class.new.perform(inbox_id: inbox.id, token: 'own-token') }
            .to have_enqueued_job(described_class)
            .with(inbox_id: inbox.id, token: kind_of(String), attempt: 1)
            .at(5.seconds.from_now)
        end
        expect(Redis::Alfred.get(key)).to be_present
        expect(Redis::Alfred.get(key)).not_to eq('own-token')
      end

      it 'carries the attempt forward on a retry' do
        stub_service({ row_locked: [42] })

        expect { described_class.new.perform(inbox_id: inbox.id, attempt: 2) }
          .to have_enqueued_job(described_class).with(inbox_id: inbox.id, token: kind_of(String), attempt: 3)
      end

      it 'stops re-enqueueing at the attempt cap' do
        stub_service({ row_locked: [42] })

        expect { described_class.new.perform(inbox_id: inbox.id, attempt: described_class::LOCKED_ROW_MAX_RETRIES) }
          .not_to have_enqueued_job(described_class)
      end

      it 'does not re-enqueue when no row was locked' do
        stub_service({ no_eligible_agent: [44] })

        expect { described_class.new.perform(inbox_id: inbox.id) }.not_to have_enqueued_job(described_class)
      end
    end

    context 'when inbox does not exist' do
      it 'returns early without processing' do
        expect(AutoAssignment::AssignmentService).not_to receive(:new)

        described_class.new.perform(inbox_id: 999_999)
      end
    end

    context 'when an error occurs' do
      it 'logs the error and re-raises in test environment' do
        service = instance_double(AutoAssignment::AssignmentService)
        allow(AutoAssignment::AssignmentService).to receive(:new).and_return(service)
        allow(service).to receive(:perform_bulk_assignment).and_raise(StandardError, 'Something went wrong')
        allow(Rails.logger).to receive(:error)

        expect do
          described_class.new.perform(inbox_id: inbox.id)
        end.to raise_error(StandardError, 'Something went wrong')

        expect(Rails.logger).to have_received(:error).with("Bulk assignment failed for inbox #{inbox.id}: Something went wrong")
      end
    end
  end

  describe '.enqueue_for_inbox' do
    after { Redis::Alfred.delete(format(Redis::Alfred::AUTO_ASSIGNMENT_IN_FLIGHT_KEY, inbox_id: inbox.id)) }

    it 'enqueues one run per inbox and coalesces concurrent triggers' do
      expect do
        expect(described_class.enqueue_for_inbox(inbox.id)).to be(true)
        expect(described_class.enqueue_for_inbox(inbox.id)).to be(false)
      end.to have_enqueued_job(described_class).with(inbox_id: inbox.id, token: kind_of(String)).exactly(:once)
    end

    it 'schedules the run after the given wait and keeps the gate' do
      freeze_time do
        expect { described_class.enqueue_for_inbox(inbox.id, wait: 5.seconds, attempt: 1) }
          .to have_enqueued_job(described_class).with(inbox_id: inbox.id, token: kind_of(String), attempt: 1).at(5.seconds.from_now)
      end
      expect(described_class.enqueue_for_inbox(inbox.id)).to be(false)
    end

    it 'does not release a newer run marker when its own token is stale' do
      key = format(Redis::Alfred::AUTO_ASSIGNMENT_IN_FLIGHT_KEY, inbox_id: inbox.id)
      Redis::Alfred.set(key, 'newer-token', ex: 300)
      allow(AutoAssignment::AssignmentService).to receive(:new)
        .and_return(instance_double(AutoAssignment::AssignmentService, perform_bulk_assignment: 0, skipped: { no_candidate_conversations: [] },
                                                                       locked_conversation_ids: []))

      described_class.new.perform(inbox_id: inbox.id, token: 'stale-token')

      expect(Redis::Alfred.get(key)).to eq('newer-token')
    end
  end

  describe 'job configuration' do
    it 'is queued in the default queue' do
      expect(described_class.queue_name).to eq('default')
    end
  end
end
