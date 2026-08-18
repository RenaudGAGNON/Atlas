# frozen_string_literal: true

module Atlas
  module Mission
    class Checkpoint
      attr_reader :id, :mission_id, :snapshot, :created_at

      def initialize(id:, mission_id:, snapshot:, created_at: nil)
        @id = id.to_i
        @mission_id = mission_id.is_a?(Atlas::Types::MissionId) ? mission_id : Atlas::Types::MissionId.new(mission_id)
        @snapshot = snapshot.transform_keys(&:to_s)
        @created_at = created_at || Time.now.utc
        freeze
      end

      def step_states
        snapshot.fetch("step_states", {})
      end

      def blackboard_snapshot
        snapshot.fetch("blackboard_snapshot", {})
      end

      def runtime_cursor
        snapshot.fetch("runtime_cursor", {})
      end

      def cost_tokens
        snapshot.fetch("cost_tokens", 0)
      end
    end
  end
end
