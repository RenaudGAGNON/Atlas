# frozen_string_literal: true

module Atlas
  module Mission
    # Bridges in-memory Atlas::Workflow::WorkflowRun with PostgreSQL persistence.
    class WorkflowRunRepository
      def initialize(db, mission_repo: nil, blackboard_store: nil)
        @db = db
        @mission_repo = mission_repo || MissionRepository.new(db)
        @blackboard = blackboard_store || SequelBlackboardStore.new(db)
      end

      def save!(mission:, run:)
        @mission_repo.save!(mission_from_run(mission, run))
        sync_blackboard!(mission.id, run.blackboard)
        run
      end

      def load!(mission_id:, workflow:)
        mission = @mission_repo.find(mission_id)
        raise Atlas::Types::NotFoundError, "mission #{mission_id} not found" unless mission

        blackboard = flatten_blackboard(@blackboard.snapshot(mission_id: mission.id))
        run = Atlas::Workflow::WorkflowRun.new(
          workflow: workflow,
          inputs: mission.inputs,
          blackboard: blackboard
        )

        apply_run_state!(run, mission)
        run
      end

      def build_workflow_run(workflow:, mission:, inputs: {})
        run = Atlas::Workflow::WorkflowRun.new(workflow: workflow, inputs: inputs, blackboard: {})
        apply_run_state!(run, mission)
        run
      end

      private

      def mission_from_run(mission, run)
        step_runs = run.step_runs.map do |step_id, workflow_step|
          StepRun.new(
            mission_id: mission.id,
            step_id: step_id,
            step_type: workflow_step_type(mission, step_id),
            status: workflow_step.status,
            attempt: workflow_step.attempt,
            depends_on: mission_step_depends(mission, step_id),
            payload: workflow_step_payload(workflow_step)
          )
        end

        Mission.new(
          id: mission.id,
          team_id: mission.team_id,
          workflow_id: mission.workflow_id,
          objective: mission.objective,
          status: run.status,
          constraints: mission.constraints,
          inputs: run.inputs,
          created_at: mission.created_at,
          updated_at: mission.updated_at,
          step_runs: step_runs
        )
      end

      def apply_run_state!(run, mission)
        run.instance_variable_set(:@status, mission.status)
        mission.step_runs.each do |step_run|
          wf_step = run.step_run(step_run.step_id)
          next unless wf_step

          rehydrate_workflow_step!(wf_step, step_run)
        end
      end

      def rehydrate_workflow_step!(wf_step, step_run)
        wf_step.instance_variable_set(:@status, Atlas::Workflow::StepStatus.coerce(step_run.status))
        wf_step.instance_variable_set(:@attempt, step_run.attempt)
        payload = step_run.payload
        wf_step.instance_variable_set(:@output, payload["output"])
        wf_step.instance_variable_set(:@error, payload["error"])
        wf_step.instance_variable_set(:@started_at, parse_time(payload["started_at"]))
        wf_step.instance_variable_set(:@finished_at, parse_time(payload["finished_at"]))
      end

      def sync_blackboard!(mission_id, blackboard)
        @blackboard.restore_snapshot!(
          mission_id: mission_id,
          snapshot: blackboard.transform_keys(&:to_s).transform_values do |entries|
            entries.transform_keys(&:to_s).transform_values do |value|
              { "value" => value, "version" => 1 }
            end
          end
        )
      end

      def flatten_blackboard(snapshot)
        snapshot.transform_values do |entries|
          entries.transform_values { |meta| meta["value"] }
        end
      end

      def workflow_step_type(mission, step_id)
        mission.step_runs.find { |sr| sr.step_id == step_id.to_s }&.step_type || "unknown"
      end

      def mission_step_depends(mission, step_id)
        mission.step_runs.find { |sr| sr.step_id == step_id.to_s }&.depends_on || []
      end

      def workflow_step_payload(workflow_step)
        {
          "output" => workflow_step.output,
          "error" => workflow_step.error,
          "started_at" => workflow_step.started_at&.iso8601,
          "finished_at" => workflow_step.finished_at&.iso8601
        }.compact
      end

      def parse_time(value)
        return nil unless value

        Time.parse(value.to_s).utc
      end
    end
  end
end
