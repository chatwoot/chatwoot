require 'rails_helper'

RSpec.describe OpentelemetryConfig do
  let(:exporter) { OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new }
  let(:release) { 'abc123' }
  let(:environment) { 'staging' }

  around do |example|
    previous_provider = OpenTelemetry.tracer_provider
    described_class.reset!
    example.run
  ensure
    OpenTelemetry.tracer_provider.shutdown
    OpenTelemetry.tracer_provider = previous_provider
    described_class.reset!
  end

  before do
    stub_const('GIT_HASH', release)
    {
      'OTEL_PROVIDER' => 'langfuse',
      'LANGFUSE_BASE_URL' => 'https://langfuse.example.com',
      'LANGFUSE_PUBLIC_KEY' => 'public-key',
      'LANGFUSE_SECRET_KEY' => 'secret-key',
      'LANGFUSE_ENVIRONMENT' => environment
    }.each { |name, value| InstallationConfig.find_or_initialize_by(name: name).update!(value: value) }
    allow(OpenTelemetry::Exporter::OTLP::Exporter).to receive(:new).and_return(exporter)
  end

  def exported_attributes
    described_class.tracer.in_span('llm.parent') do
      described_class.tracer.in_span('llm.child', attributes: { 'custom' => 'value' }) { nil }
    end
    OpenTelemetry.tracer_provider.force_flush
    exporter.finished_spans.to_h { |span| [span.name, span.attributes.to_h] }
  end

  it 'exports the release and environment on parent and child spans' do
    langfuse_attributes = { 'langfuse.release' => 'abc123', 'langfuse.environment' => 'staging' }

    expect(exported_attributes).to eq(
      'llm.parent' => langfuse_attributes,
      'llm.child' => langfuse_attributes.merge('custom' => 'value')
    )
  end

  context 'when the git hash is unknown' do
    let(:release) { 'unknown' }

    it 'exports the environment without a release' do
      expect(exported_attributes['llm.parent']).to eq('langfuse.environment' => 'staging')
    end
  end

  context 'when the environment is not configured' do
    let(:environment) { '' }

    it 'exports the release without an environment' do
      expect(exported_attributes['llm.parent']).to eq('langfuse.release' => 'abc123')
    end
  end
end
