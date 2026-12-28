require 'rails_helper'

RSpec.describe Captain::Tools::SearchReplyDocumentationService do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:embedding) { Array.new(1536, 0.1) }
  let(:embedding_service) { instance_double(Captain::Llm::EmbeddingService, get_embedding: embedding) }
  let(:service) { described_class.new(account: account, assistant: assistant) }

  before do
    allow(Captain::Llm::EmbeddingService).to receive(:new).with(account_id: account.id).and_return(embedding_service)
  end

  describe '#execute' do
    it 'searches approved FAQs directly without invoking query translation' do
      document = create(:captain_document, assistant: assistant, external_link: 'https://example.com/refunds')
      create(:captain_assistant_response,
             assistant: assistant,
             account: account,
             question: 'How do refunds work?',
             answer: 'Refunds are processed within 5 business days.',
             documentable: document,
             embedding: embedding,
             status: :approved)
      allow(Captain::Llm::TranslateQueryService).to receive(:new)

      result = service.execute(query: 'política de reembolso')

      expect(Captain::Llm::TranslateQueryService).not_to have_received(:new)
      expect(embedding_service).to have_received(:get_embedding).with('política de reembolso')
      expect(result).to include('Question: How do refunds work?')
      expect(result).to include('Answer: Refunds are processed within 5 business days.')
      expect(result).to include('Source: https://example.com/refunds')
    end

    it 'returns a not-found message when no FAQs match' do
      expect(service.execute(query: 'unknown topic')).to eq('No FAQs found for the given query')
    end
  end
end
