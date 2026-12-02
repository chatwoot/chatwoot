require 'rails_helper'

RSpec.describe Whatsapp::CallCaptureJob do
  let(:call) { create(:call, provider: :whatsapp, status: 'completed', provider_call_id: 'wacid_job') }
  let(:service) { instance_double(Whatsapp::CallCaptureService) }

  before do
    allow(Whatsapp::CallCaptureService).to receive(:new)
      .with(call: call, event: 'call_recording_available', media_id: 'media_1').and_return(service)
  end

  it 'retries media Meta has not made available yet' do
    allow(service).to receive(:perform).and_raise(Whatsapp::CallCaptureService::MediaUnavailable)

    described_class.perform_now(call.id, 'call_recording_available', 'media_1')

    expect(described_class).to have_been_enqueued.with(call.id, 'call_recording_available', 'media_1')
  end

  it 'drops media Meta refuses, without retrying' do
    allow(service).to receive(:perform).and_raise(Whatsapp::CallCaptureService::MediaRejected)

    described_class.perform_now(call.id, 'call_recording_available', 'media_1')

    expect(described_class).not_to have_been_enqueued
  end
end
