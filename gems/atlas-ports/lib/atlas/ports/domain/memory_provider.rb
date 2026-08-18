# frozen_string_literal: true

module Atlas
  module Ports
    # Advanced memory provider — retain/recall/reflect (Hindsight or built-in).
    module MemoryProvider
      def retain(context:)
        raise NotImplementedError, "#{self.class}#retain"
      end

      def recall(query:)
        raise NotImplementedError, "#{self.class}#recall"
      end

      def reflect(job:)
        raise NotImplementedError, "#{self.class}#reflect"
      end
    end
  end
end
