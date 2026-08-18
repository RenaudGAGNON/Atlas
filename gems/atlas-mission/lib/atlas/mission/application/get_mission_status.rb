# frozen_string_literal: true

module Atlas
  module Mission
    class GetMissionStatus
      include Atlas::Types::ResultMixin

      def initialize(db, mission_repo: nil, blackboard_store: nil)
        @mission_repo = mission_repo || MissionRepository.new(db)
        @blackboard = blackboard_store || SequelBlackboardStore.new(db)
      end

      def call(mission_id:)
        mission = @mission_repo.find(mission_id)
        return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

        success(
          mission: mission,
          blackboard: @blackboard.snapshot(mission_id: mission.id),
          step_summary: mission.step_runs.map do |step|
            { step_id: step.step_id, step_type: step.step_type, status: step.status.to_s, attempt: step.attempt }
          end
        )
      end
    end
  end
end
