# frozen_string_literal: true

module Atlas
  module Ports
    # Memory recall/retain port — implemented by atlas-memory infrastructure.
    module MemoryStore
      def recall(query:, scope:, limit: 10)
        raise NotImplementedError, "#{self.class}#recall"
      end

      def retain(content:, scope:, cognitive_type:, metadata: {})
        raise NotImplementedError, "#{self.class}#retain"
      end
    end
  end
end
