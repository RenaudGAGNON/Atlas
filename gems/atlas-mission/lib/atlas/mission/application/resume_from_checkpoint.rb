# frozen_string_literal: true

module Atlas
  module Mission
    class ResumeFromCheckpoint
      include Atlas::Types::ResultMixin

      def initialize(db, mission_repo: nil, blackboard_store: nil, checkpoint_store: nil, run_repo: nil)
        @mission_repo = mission_repo || MissionRepository.new(db)
        @blackboard = blackboard_store || SequelBlackboardStore.new(db)
        @checkpoints = checkpoint_store || SequelCheckpointStore.new(db)
        @run_repo = run_repo || WorkflowRunRepository.new(
          db,
          mission_repo: @mission_repo,
          blackboard_store: @blackboard
        )
      end

      def call(mission_id:, checkpoint_id:, workflow: nil)
        checkpoint = @checkpoints.load(mission_id: mission_id, checkpoint_id: checkpoint_id)
        return failure(Atlas::Types::NotFoundError.new("checkpoint #{checkpoint_id} not found")) unless checkpoint

        mission = @mission_repo.find(mission_id)
        return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

        restore_mission_state!(mission, checkpoint)
        @mission_repo.save!(mission)
        @blackboard.restore_snapshot!(mission_id: mission.id, snapshot: checkpoint.blackboard_snapshot)

        result = { mission: mission, checkpoint: checkpoint }
        if workflow && mission.workflow_backed?
          result[:workflow_run] = @run_repo.load!(mission_id: mission.id, workflow: workflow)
        end

        success(result)
      end

      private

      def restore_mission_state!(mission, checkpoint)
        mission.instance_variable_set(
          :@status,
          MissionStatus.coerce(checkpoint.snapshot.fetch("mission_status", "running"))
        )

        checkpoint.step_states.each do |step_id, state|
          step_run = mission.step_run(step_id)
          next unless step_run

          step_run.instance_variable_set(:@status, StepRunStatus.coerce(state["status"]))
          step_run.instance_variable_set(:@attempt, state["attempt"].to_i)
          step_run.instance_variable_set(:@payload, state.fetch("payload", {}))
          step_run.instance_variable_set(:@depends_on, state.fetch("depends_on", []))
        end
      end
    end
  end
end
