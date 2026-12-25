# Langfuse filters by release and environment only on spans that carry them, and child spans do not inherit attributes.
class LangfuseSpanProcessor < OpenTelemetry::SDK::Trace::SpanProcessor
  def initialize(attributes)
    super()
    @attributes = attributes
  end

  def on_start(span, _parent_context)
    span.add_attributes(@attributes)
  end
end
