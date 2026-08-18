# frozen_string_literal: true

module Atlas
  module Mission
    class CompleteStep
      include Atlas::Types::ResultMixin

      def initialize(db, mission_repo: nil, run_repo: nil)
        @mission_repo = mission_repo || MissionRepository.new(db)
        @run_repo = run_repo
      end

      def call(mission_id:, step_id:, output: nil, error: nil)
        mission = @mission_repo.find(mission_id)
        return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

        step_run = mission.step_run(step_id)
        return failure(Atlas::Types::NotFoundError.new("step #{step_id} not found")) unless step_run

        begin
          if error
            step_run.fail!(error: error)
          else
            step_run.complete!(output: output)
          end
        rescue Atlas::Types::ValidationError => e
          return failure(e)
        end

        @mission_repo.save!(mission)
        success(step_run)
      end
    end
  end
end
