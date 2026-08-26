# frozen_string_literal: true

module Atlas
  module Ports
    module SpanExporter
      def export(span:)
        raise NotImplementedError, "#{self.class}#export"
      end
    end
  end
end
