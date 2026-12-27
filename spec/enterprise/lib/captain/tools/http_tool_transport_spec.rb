require 'rails_helper'

# Real sockets, because the same error can come before or after the request is sent and only the connection tells them apart
RSpec.describe Captain::Tools::HttpTool do
  include LoopbackServerHelpers

  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:custom_tool) { create(:captain_custom_tool, account: account, http_method: 'POST', response_template: nil) }
  let(:tool) { Captain::Tools::PublicHttpTool.new(assistant, custom_tool) }
  let(:tool_context) { Struct.new(:state).new({}) }
  let(:generic_error) { 'An error occurred while executing the request' }
  let(:outcome_unknown) { described_class::OUTCOME_UNKNOWN }
  let(:requests) { [] }
  let(:proxy_requests) { [] }

  def call_endpoint(port, http_method: 'POST', **params)
    custom_tool.update!(http_method: http_method, endpoint_url: "https://#{LoopbackServerHelpers::HOST}:#{port}/orders")
    tool.perform(tool_context, **params)
  end

  context 'when the proxy does not open a tunnel' do
    let(:port) { start_https_server(requests) { nil } }

    {
      'never answers' => :hang,
      'closes the connection' => '',
      'resets the connection' => :reset,
      'answers with something other than HTTP' => "nonsense\r\n\r\n",
      'refuses' => "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n"
    }.each do |failure, reply|
      it "reads as an error when the proxy #{failure}, because the write was not sent" do
        result = with_modified_env('http_proxy' => start_proxy(proxy_requests, reply)) { call_endpoint(port) }

        expect(result).to eq(generic_error)
        expect(proxy_requests).to eq(["CONNECT 127.0.0.1:#{port} HTTP/1.1"])
        expect(requests).to be_empty
      end
    end
  end

  context 'when the proxy opens a tunnel' do
    it 'says the tool may have run when the answer times out' do
      port = start_https_server(requests) { nil }

      result = with_modified_env('http_proxy' => start_proxy(proxy_requests, :tunnel)) { call_endpoint(port) }

      expect(result).to eq(outcome_unknown)
      expect(requests).to eq(['POST /orders HTTP/1.1'])
    end

    it 'says the tool may have run when a redirect after the write cannot connect' do
      port = start_https_server(requests) do |connection|
        connection.write("HTTP/1.1 303 See Other\r\nLocation: /done\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        connection.close
      end

      result = with_modified_env('http_proxy' => start_proxy(proxy_requests, :tunnel, '')) { call_endpoint(port) }

      expect(result).to eq(outcome_unknown)
      expect(proxy_requests.size).to eq(2)
      expect(requests).to eq(['POST /orders HTTP/1.1'])
    end
  end

  context 'without a proxy' do
    it 'reads as an error when the TLS handshake fails' do
      port = start_server(&:close)

      expect(call_endpoint(port)).to eq(generic_error)
    end

    it 'reads as an error when the connection is refused' do
      port = TCPServer.open('127.0.0.1', 0) { |server| server.addr[1] }

      expect(call_endpoint(port)).to eq(generic_error)
    end

    it 'reads as an error when the host does not resolve' do
      allow(Resolv).to receive(:getaddresses).with(LoopbackServerHelpers::HOST).and_return([])

      expect(call_endpoint(443)).to eq(generic_error)
    end

    it 'says every kind of write may have run when its answer times out, and keeps GET generic' do
      port = start_https_server(requests) { nil }

      results = %w[POST PUT PATCH DELETE GET].index_with { |http_method| call_endpoint(port, http_method: http_method) }

      expect(results).to eq('POST' => outcome_unknown, 'PUT' => outcome_unknown, 'PATCH' => outcome_unknown,
                            'DELETE' => outcome_unknown, 'GET' => generic_error)
      expect(requests.map { |line| line.split.first }.uniq).to eq(%w[POST PUT PATCH DELETE GET])
    end

    it 'says the tool may have run when the connection resets after the request' do
      port = start_https_server(requests) { |_connection, socket| reset(socket) }

      expect(call_endpoint(port)).to eq(outcome_unknown)
      expect(requests).to eq(['POST /orders HTTP/1.1'])
    end

    it 'says the tool may have run when the server received only part of the request' do
      custom_tool.update!(request_template: '{{ note }}')
      received = []
      port = start_server do |socket|
        received << accept_tls(socket).readpartial(100)
        reset(socket)
      end

      expect(call_endpoint(port, note: 'x' * 8.megabytes)).to eq(outcome_unknown)
      expect(received.first).to start_with('POST /orders')
    end
  end
end
