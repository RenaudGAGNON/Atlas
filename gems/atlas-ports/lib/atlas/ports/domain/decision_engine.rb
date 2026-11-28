# frozen_string_literal: true

module Atlas
  module Ports
    # Jev-like typed decisions: state + questions → structured answers.
    module DecisionEngine
      def decide(state:, questions:, model: nil)
        raise NotImplementedError, "#{self.class}#decide"
      end
    end
  end
end
