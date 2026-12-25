require 'rails_helper'

RSpec.describe Inboxes::UnassignRemovedMembersJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: false) }
  let(:removed) { create(:user, account: account, role: :agent) }
  let(:remaining) { create(:user, account: account, role: :agent) }

  before { inbox.add_members([remaining.id]) }

  it 'clears active assignments only for removed members in this inbox' do
    active = %i[open pending snoozed].map { |status| create_assignment(status: status) }
    resolved = create_assignment(status: :resolved)
    kept = create_assignment(assignee: remaining)
    other = create_assignment(inbox: create(:inbox, account: account, enable_auto_assignment: false))

    described_class.perform_now(inbox, [removed.id])

    expect(active.map { |conversation| conversation.reload.assignee_id }).to all(be_nil)
    expect(resolved.reload.assignee_id).to eq(removed.id)
    expect(kept.reload.assignee_id).to eq(remaining.id)
    expect(other.reload.assignee_id).to eq(removed.id)
  end

  it 'continues from the last processed id and stops after the final batch' do
    stub_const('Inboxes::UnassignRemovedMembersJob::BATCH_SIZE', 1)
    first = create_assignment
    second = create_assignment

    expect { described_class.perform_now(inbox, [removed.id]) }
      .to have_enqueued_job(described_class).with(inbox, [removed.id], first.id).once
    expect(first.reload.assignee_id).to be_nil
    expect(second.reload.assignee_id).to eq(removed.id)

    expect { described_class.perform_now(inbox, [removed.id], first.id) }.not_to have_enqueued_job(described_class)
    expect(second.reload.assignee_id).to be_nil
  end

  it 'keeps assignments changed or resolved after the batch was read' do
    first = create_assignment
    reassigned = create_assignment
    resolved = create_assignment
    allow(Rails.configuration.dispatcher).to receive(:dispatch) do |name, _time, data|
      next unless name == 'assignee.changed' && data[:conversation].id == first.id

      reassigned.update!(assignee: remaining)
      resolved.update!(status: :resolved)
    end

    described_class.perform_now(inbox, [removed.id])

    expect(first.reload.assignee_id).to be_nil
    expect(reassigned.reload.assignee_id).to eq(remaining.id)
    expect(resolved.reload.assignee_id).to eq(removed.id)
  end

  it 'leaves a member who rejoined before cleanup assigned' do
    conversation = create_assignment
    inbox.add_members([removed.id])

    described_class.perform_now(inbox, [removed.id])

    expect(conversation.reload.assignee_id).to eq(removed.id)
  end

  it 'broadcasts the unassigned conversation to remaining agents once across retries' do
    conversation = create_assignment
    allow(ActionCableBroadcastJob).to receive(:perform_later)
    allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

    2.times { described_class.perform_now(inbox, [removed.id]) }

    expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(
      'assignee.changed', kind_of(Time),
      hash_including(conversation: conversation, changed_attributes: hash_including('assignee_id' => [removed.id, nil]))
    ).once
    expect(ActionCableBroadcastJob).to have_received(:perform_later).with(
      a_collection_containing_exactly(remaining.pubsub_token), 'assignee.changed',
      hash_including(id: conversation.display_id, meta: hash_including(assignee: nil))
    ).once
  end

  def create_assignment(**attributes)
    create(:conversation, account: account, inbox: inbox, assignee: removed, **attributes)
  end
end
