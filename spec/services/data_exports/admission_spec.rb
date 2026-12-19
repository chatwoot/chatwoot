require 'rails_helper'

RSpec.describe DataExports::Admission do
  let(:account) { create(:account) }
  let(:requester) { create(:user, account: account, role: :administrator) }
  let(:admission) { described_class.new(account) }

  def admit(type = 'contacts')
    admission.create!(requester: requester, type: type, options: { column_names: ['name'] })
  end

  it 'shares the two slots and retries a stalled entry in place' do
    first = admit
    admit('conversations')
    expect { admit }.to raise_error(described_class::CapacityExceeded)
    expect { admission.retry!(first) }.to raise_error(described_class::RetryUnavailable)
    old_run = first.active_run_id
    travel 16.minutes do
      replacement = admission.retry!(first)
      expect(replacement.id).to eq(first.id)
      expect(replacement.active_run_id).not_to eq(old_run)
    end
    expect(admission.capacity).to eq(limit: 2, in_use: 2)
  end

  it 'requires a slot for a failed entry and releases the slot on completion' do
    failed = admit.tap { |export| export.update!(status: :failed) }
    active = admit
    admit
    expect { admission.retry!(failed) }.to raise_error(described_class::CapacityExceeded)
    active.update!(status: :completed)
    expect(admission.retry!(failed)).to be_pending
  end
end
