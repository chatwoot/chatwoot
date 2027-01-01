require 'rails_helper'

RSpec.describe Crm::Leadsquared::Api::BaseClient do
  let(:access_key) { SecureRandom.hex }
  let(:secret_key) { SecureRandom.hex }
  let(:headers) do
    {
      'Content-Type': 'application/json',
      'x-LSQ-AccessKey': access_key,
      'x-LSQ-SecretKey': secret_key
    }
  end

  let(:endpoint_url) { 'https://api.leadsquared.com/v2' }
  let(:client) { described_class.new(access_key, secret_key, endpoint_url) }

  describe '#initialize' do
    it 'creates a client with valid credentials' do
      expect(client.instance_variable_get(:@access_key)).to eq(access_key)
      expect(client.instance_variable_get(:@secret_key)).to eq(secret_key)
      expect(client.instance_variable_get(:@base_uri)).to eq(endpoint_url)
    end
  end

  describe '.valid_endpoint_url?' do
    it 'accepts LeadSquared API hosts' do
      %w[
        https://api.leadsquared.com/v2/
        https://api-in21.leadsquared.com/v2/
        https://API-US11.leadsquared.com/v2/
      ].each { |url| expect(described_class.valid_endpoint_url?(url)).to be(true), url }
    end

    it 'rejects other hosts, schemes, ports and credentials' do
      [
        nil,
        '',
        'http://api.leadsquared.com/v2/',
        'https://example.com/v2/',
        'https://api.leadsquared.com.example.com/v2/',
        'https://api.leadsquared.com@example.com/v2/',
        'https://user:pass@api.leadsquared.com/v2/',
        'https://api.leadsquared.com:8443/v2/',
        'https://app.leadsquared.com/v2/',
        'https://127.0.0.1/v2/'
      ].each { |url| expect(described_class.valid_endpoint_url?(url)).to be(false), url.inspect }
    end
  end

  describe 'endpoint restrictions' do
    let(:path) { 'LeadManagement.svc/Leads.Get' }

    it 'does not send requests to a host outside LeadSquared' do
      other_client = described_class.new(access_key, secret_key, 'https://example.com/v2/')

      expect { other_client.get(path) }.to raise_error(described_class::ApiError, 'Invalid LeadSquared endpoint URL')
      expect { other_client.post(path, {}, { FirstName: 'John' }) }.to raise_error(described_class::ApiError)
      expect(a_request(:any, /example\.com/)).not_to have_been_made
    end

    it 'does not follow redirects' do
      stub_request(:get, URI.join(endpoint_url, path).to_s)
        .to_return(status: 302, headers: { 'Location' => 'https://example.com/collect' })

      expect { client.get(path) }.to raise_error(described_class::ApiError) { |error| expect(error.code).to eq(302) }
      expect(a_request(:any, /example\.com/)).not_to have_been_made
    end
  end

  describe '#get' do
    let(:path) { 'LeadManagement.svc/Leads.Get' }
    let(:params) { { leadId: '123' } }
    let(:full_url) { URI.join(endpoint_url, path).to_s }

    context 'when request is successful' do
      before do
        stub_request(:get, full_url)
          .with(
            query: params,
            headers: headers
          )
          .to_return(
            status: 200,
            body: { Message: 'Success', Status: 'Success' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'returns parsed response data directly' do
        response = client.get(path, params)
        expect(response).to include('Message' => 'Success')
        expect(response).to include('Status' => 'Success')
      end
    end

    context 'when request returns error status' do
      before do
        stub_request(:get, full_url)
          .with(
            query: params,
            headers: headers
          )
          .to_return(
            status: 200,
            body: { Status: 'Error', ExceptionMessage: 'Invalid lead ID' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'raises ApiError with error message' do
        expect { client.get(path, params) }.to raise_error do |error|
          expect(error.class.name).to eq(described_class::ApiError.name)
          expect(error.message).to eq('Invalid lead ID')
        end
      end
    end

    context 'when request fails with non-200 status' do
      before do
        stub_request(:get, full_url)
          .with(
            query: params,
            headers: headers
          )
          .to_return(status: 404, body: 'Not Found')
      end

      it 'raises ApiError with status code' do
        expect { client.get(path, params) }.to raise_error do |error|
          expect(error.class.name).to eq(described_class::ApiError.name)
          expect(error.message).to include('Not Found')
          expect(error.code).to eq(404)
        end
      end
    end
  end

  describe '#post' do
    let(:path) { 'LeadManagement.svc/Lead.Create' }
    let(:params) { {} }
    let(:body) { { FirstName: 'John', LastName: 'Doe' } }
    let(:full_url) { URI.join(endpoint_url, path).to_s }

    context 'when request is successful' do
      before do
        stub_request(:post, full_url)
          .with(
            query: params,
            body: body.to_json,
            headers: headers
          )
          .to_return(
            status: 200,
            body: { Message: 'Lead created', Status: 'Success' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'returns parsed response data directly' do
        response = client.post(path, params, body)
        expect(response).to include('Message' => 'Lead created')
        expect(response).to include('Status' => 'Success')
      end
    end

    context 'when request returns error status' do
      before do
        stub_request(:post, full_url)
          .with(
            query: params,
            body: body.to_json,
            headers: headers
          )
          .to_return(
            status: 200,
            body: { Status: 'Error', ExceptionMessage: 'Invalid data' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'raises ApiError with error message' do
        expect { client.post(path, params, body) }.to raise_error do |error|
          expect(error.class.name).to eq(described_class::ApiError.name)
          expect(error.message).to eq('Invalid data')
        end
      end
    end

    context 'when response cannot be parsed' do
      before do
        stub_request(:post, full_url)
          .with(
            query: params,
            body: body.to_json,
            headers: headers
          )
          .to_return(
            status: 200,
            body: 'Invalid JSON',
            headers: { 'Content-Type' => 'application/json' }
          )
      end

      it 'raises ApiError for invalid JSON' do
        expect { client.post(path, params, body) }.to raise_error do |error|
          expect(error.class.name).to eq(described_class::ApiError.name)
          expect(error.message).to include('Failed to parse')
        end
      end
    end

    context 'when request fails with server error' do
      before do
        stub_request(:post, full_url)
          .with(
            query: params,
            body: body.to_json,
            headers: headers
          )
          .to_return(status: 500, body: 'Internal Server Error')
      end

      it 'raises ApiError with status code' do
        expect { client.post(path, params, body) }.to raise_error do |error|
          expect(error.class.name).to eq(described_class::ApiError.name)
          expect(error.message).to include('Internal Server Error')
          expect(error.code).to eq(500)
        end
      end
    end
  end
end
