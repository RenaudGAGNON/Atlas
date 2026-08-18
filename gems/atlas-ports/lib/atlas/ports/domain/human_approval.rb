# frozen_string_literal: true

module Atlas
  module Ports
    module HumanApproval
      def request(action:, context:)
        raise NotImplementedError, "#{self.class}#request"
      end

      def pending?(request_id:)
        raise NotImplementedError, "#{self.class}#pending?"
      end

      def resolve(request_id:, approved:, reason: nil)
        raise NotImplementedError, "#{self.class}#resolve"
      end
    end
  end
end
