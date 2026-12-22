require 'rails_helper'

RSpec.describe Licensing::Installation::Fingerprint do
  let(:current) { { 'hostname' => 'node1', 'machine_id' => 'abc', 'domain' => 'chat.acme.vn' } }

  it 'only constrains the keys present in the binding' do
    expect(described_class.mismatches({}, current)).to eq([])
    expect(described_class.mismatches(nil, current)).to eq([])
    expect(described_class.mismatches({ 'domain' => 'chat.acme.vn' }, current)).to eq([])
  end

  it 'reports mismatching keys, case-insensitively' do
    expect(described_class.mismatches({ 'domain' => 'CHAT.ACME.VN', 'machine_id' => 'zzz' }, current)).to eq(['machine_id'])
  end

  it 'supports wildcard domains' do
    expect(described_class.mismatches({ 'domain' => '*.acme.vn' }, current)).to eq([])
    expect(described_class.mismatches({ 'domain' => '*.other.vn' }, current)).to eq(['domain'])
  end
end
