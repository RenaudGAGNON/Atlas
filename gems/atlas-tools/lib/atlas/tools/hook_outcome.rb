# frozen_string_literal: true

module Atlas
  module Tools
    HookOutcome = Data.define(:decision, :reason, :params) do
      def self.allow(params: nil)
        new(decision: :allow, reason: nil, params: params)
      end

      def self.deny(reason)
        new(decision: :deny, reason: reason.to_s, params: nil)
      end

      def self.modify(params, reason: "modified")
        new(decision: :modify, reason: reason, params: params)
      end

      def deny?
        decision == :deny
      end

      def modify?
        decision == :modify
      end
    end
  end
end
