require 'rails_helper'

RSpec.describe InstallationLicenseEvent do
  it 'chains events and detects tampering' do
    described_class.record!('a', data: { x: 1, y: { b: 2, a: 1 } })
    described_class.record!('b', license_id: 'lic_1', data: { z: [1, 2] })
    expect(described_class.verify_chain).to be_nil

    first = described_class.order(:id).first
    described_class.where(id: first.id).update_all(data: { x: 999 }) # rubocop:disable Rails/SkipsModelValidations
    expect(described_class.verify_chain).to eq(first.id)
  end

  it 'is append-only' do
    event = described_class.record!('a')
    expect { event.update!(event_type: 'b') }.to raise_error(ActiveRecord::ReadOnlyRecord)
    expect { event.destroy }.to raise_error(ActiveRecord::ReadOnlyRecord)
  end
end
