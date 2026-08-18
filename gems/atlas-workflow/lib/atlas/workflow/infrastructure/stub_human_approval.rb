# frozen_string_literal: true

module Atlas
  module Workflow
    class StubHumanApproval
      include Atlas::Ports::HumanApproval

      attr_accessor :auto_approve

      def initialize(auto_approve: true)
        @auto_approve = auto_approve
        @requests = {}
      end

      def request(action:, context:)
        request_id = SecureRandom.uuid
        @requests[request_id] = { action: action, context: context, approved: auto_approve }
        { request_id: request_id, approved: auto_approve }
      end

      def pending?(request_id:)
        req = @requests[request_id.to_s]
        req.nil? ? false : req[:approved].nil?
      end

      def resolve(request_id:, approved:, reason: nil)
        req = @requests[request_id.to_s]
        return nil unless req

        req[:approved] = approved
        req[:reason] = reason
        req
      end
    end
  end
end
