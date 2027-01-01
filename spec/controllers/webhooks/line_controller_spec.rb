require 'rails_helper'

RSpec.describe 'Webhooks::LineController', type: :request do
  describe 'POST /webhooks/line/{:line_channel_id}' do
    it 'calls the line events job with only the channel id and the signed body' do
      allow(Webhooks::LineEventsJob).to receive(:perform_later)
      post '/webhooks/line/line_channel_id?content=query', params: { content: 'hello' }.to_json,
                                                           headers: { 'CONTENT_TYPE' => 'application/json', 'X-Line-Signature' => 'sig' }
      expect(response).to have_http_status(:success)
      expect(Webhooks::LineEventsJob).to have_received(:perform_later)
        .with(params: { line_channel_id: 'line_channel_id' }, signature: 'sig', post_body: { content: 'hello' }.to_json)
    end

    it 'processes the signed request body when the query string has conflicting fields' do
      line_channel = create(:channel_line)
      body = { destination: 'body-destination', events: [] }.to_json
      signature = Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', line_channel.line_channel_secret, body))
      query = Rack::Utils.build_nested_query(line: { destination: 'query-destination', events: [{ type: 'message' }] })
      process_service = instance_double(Line::IncomingMessageService, perform: nil)
      allow(Line::IncomingMessageService).to receive(:new).and_return(process_service)

      perform_enqueued_jobs(only: Webhooks::LineEventsJob) do
        post "/webhooks/line/#{line_channel.line_channel_id}?#{query}",
             params: body,
             headers: { 'CONTENT_TYPE' => 'application/json', 'X-Line-Signature' => signature }
      end

      expect(response).to have_http_status(:success)
      expect(Line::IncomingMessageService).to have_received(:new)
        .with(inbox: line_channel.inbox, params: { 'destination' => 'body-destination', 'events' => [] })
    end
  end
end
