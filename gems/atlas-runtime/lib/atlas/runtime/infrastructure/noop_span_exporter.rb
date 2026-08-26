# frozen_string_literal: true

module Atlas
  module Runtime
    # No-op SpanExporter — interface stub for future OTLP / Jaeger backends.
    class NoopSpanExporter
      include Atlas::Ports::SpanExporter

      def export(span:)
        nil
      end
    end
  end
end
