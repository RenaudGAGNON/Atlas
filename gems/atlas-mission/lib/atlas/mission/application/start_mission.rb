# frozen_string_literal: true

module Atlas
  module Mission
    class StartMission
      include Atlas::Types::ResultMixin

      def initialize(db, loader: MissionYamlLoader.new, mission_repo: nil)
        @db = db
        @loader = loader
        @mission_repo = mission_repo || MissionRepository.new(db)
      end

      def call(path:, mission_id: nil, inputs: {})
        definition = @loader.load_file(path)
        return definition if definition.failure?

        attrs = definition.value!
        dag_result = BmadStubPlanner.validate_dag!
        return dag_result if dag_result.failure?

        id = mission_id || attrs[:id] || SecureRandom.uuid
        step_runs = BmadStubPlanner.steps.map do |step|
          StepRun.new(
            mission_id: id,
            step_id: step[:step_id],
            step_type: step[:step_type],
            depends_on: step[:depends_on],
            payload: step[:payload] || {}
          )
        end

        mission = Mission.new(
          id: id,
          team_id: attrs[:team_id],
          objective: attrs[:objective],
          constraints: attrs[:constraints],
          inputs: inputs,
          step_runs: step_runs
        ).mark_running!

        @mission_repo.save!(mission)
        success(mission)
      end
    end
  end
end
