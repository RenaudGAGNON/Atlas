# frozen_string_literal: true

module Atlas
  module Mission
    class CreateCheckpoint
      include Atlas::Types::ResultMixin

      def initialize(db, mission_repo: nil, blackboard_store: nil, checkpoint_store: nil)
        @mission_repo = mission_repo || MissionRepository.new(db)
        @blackboard = blackboard_store || SequelBlackboardStore.new(db)
        @checkpoints = checkpoint_store || SequelCheckpointStore.new(db)
      end

      def call(mission_id:, runtime_cursor: {}, cost_tokens: 0)
        mission = @mission_repo.find(mission_id)
        return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

        snapshot = {
          mission_id: mission.id.to_s,
          mission_status: mission.status.to_s,
          step_states: mission.step_runs.to_h do |step|
            [step.step_id, step.to_h.except(:id, :mission_id)]
          end,
          blackboard_snapshot: @blackboard.snapshot(mission_id: mission.id),
          runtime_cursor: runtime_cursor,
          cost_tokens: cost_tokens,
          created_at: Time.now.utc.iso8601
        }

        checkpoint = @checkpoints.save(mission_id: mission.id, payload: snapshot)
        success(checkpoint)
      end
    end
  end
end
