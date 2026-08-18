# frozen_string_literal: true

module Atlas
  module Swarm
    class TaskOffer
      STATUSES = %w[open claimed completed cancelled].freeze

      attr_reader :id, :mission_id, :step_id, :role, :status, :claimed_by,
                  :claimed_at, :depends_on, :payload

      def initialize(**attrs)
        assign_identity(attrs)
        assign_state(attrs)
      end

      def open?
        status == "open"
      end

      def claimed?
        status == "claimed"
      end

      def completed?
        status == "completed"
      end

      def to_h
        {
          id: id,
          mission_id: mission_id,
          step_id: step_id,
          role: role,
          status: status,
          claimed_by: claimed_by,
          claimed_at: claimed_at.respond_to?(:iso8601) ? claimed_at.iso8601 : claimed_at,
          depends_on: depends_on,
          payload: payload
        }
      end

      private

      def assign_identity(attrs)
        @id = attrs[:id].to_s
        @mission_id = attrs[:mission_id].to_s
        @step_id = attrs[:step_id].to_s
        @role = attrs[:role].to_s
      end

      def assign_state(attrs)
        @status = attrs[:status].to_s
        @claimed_by = attrs[:claimed_by]
        @claimed_at = attrs[:claimed_at]
        @depends_on = Array(attrs[:depends_on]).map(&:to_s)
        @payload = attrs[:payload].is_a?(Hash) ? attrs[:payload] : {}
      end
    end
  end
end
