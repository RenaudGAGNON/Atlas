# frozen_string_literal: true

module Atlas
  module Mission
    class StartWorkflowRun
      include Atlas::Types::ResultMixin

      def initialize(db, workflow_loader: Atlas::Workflow::LoadWorkflow.new, mission_repo: nil, run_repo: nil)
        @db = db
        @workflow_loader = workflow_loader
        @mission_repo = mission_repo || MissionRepository.new(db)
        @run_repo = run_repo || WorkflowRunRepository.new(db, mission_repo: @mission_repo)
      end

      def call(workflow_path:, inputs: {}, mission_id: nil)
        workflow_result = @workflow_loader.call(workflow_path)
        return workflow_result if workflow_result.failure?

        workflow = workflow_result.value!
        dag_result = Atlas::Workflow::DagValidator.validate!(workflow.steps)
        return dag_result if dag_result.failure?

        id = mission_id || SecureRandom.uuid
        step_runs = workflow.steps.map do |step|
          StepRun.new(
            mission_id: id,
            step_id: step.id,
            step_type: step.type,
            depends_on: step.depends_on,
            payload: step_payload(step)
          )
        end

        mission = Mission.new(
          id: id,
          team_id: workflow.team,
          workflow_id: workflow.id.to_s,
          objective: "Workflow #{workflow.id}",
          inputs: inputs.transform_keys(&:to_s),
          step_runs: step_runs
        ).mark_running!

        @mission_repo.save!(mission)

        run = Atlas::Workflow::WorkflowRun.new(workflow: workflow, inputs: mission.inputs)
        run.mark_running!
        @run_repo.save!(mission: mission, run: run)

        success(mission: mission, workflow: workflow, workflow_run: run)
      end

      private

      def step_payload(step)
        payload = {}
        payload["role"] = step.role if step.role
        payload["handler"] = step.handler if step.handler
        payload["on_reject"] = step.on_reject if step.on_reject
        payload
      end
    end
  end
end
