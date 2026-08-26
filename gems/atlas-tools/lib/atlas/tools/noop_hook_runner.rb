# frozen_string_literal: true

module Atlas
  module Tools
    class NoopHookRunner
      include Atlas::Ports::HookRunner

      def emit(event:, payload: {})
        HookOutcome.allow(params: payload[:params] || payload["params"])
      end
    end
  end
end
