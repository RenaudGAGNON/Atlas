# frozen_string_literal: true

module Atlas
  module Mission
    class AdvanceStep
      include Atlas::Types::ResultMixin

      def initialize(db, mission_repo: nil)
        @mission_repo = mission_repo || MissionRepository.new(db)
      end

      def call(mission_id:, step_id:)
        mission = @mission_repo.find(mission_id)
        return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

        step_run = mission.step_run(step_id)
        return failure(Atlas::Types::NotFoundError.new("step #{step_id} not found")) unless step_run

        begin
          step_run.advance!
        rescue Atlas::Types::ValidationError => e
          return failure(e)
        end

        @mission_repo.save!(mission)
        success(step_run)
      end
    end
  end
end
