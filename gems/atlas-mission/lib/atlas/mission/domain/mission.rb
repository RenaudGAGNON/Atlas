# frozen_string_literal: true

module Atlas
  module Mission
    class Mission
      attr_reader :id, :team_id, :workflow_id, :objective, :status, :constraints,
                  :inputs, :created_at, :updated_at, :step_runs

      def initialize(
        id:,
        team_id:,
        objective:,
        workflow_id: nil,
        status: MissionStatus::PENDING,
        constraints: {},
        inputs: {},
        created_at: nil,
        updated_at: nil,
        step_runs: []
      )
        @id = id.is_a?(Atlas::Types::MissionId) ? id : Atlas::Types::MissionId.new(id)
        @team_id = team_id.to_s
        @workflow_id = workflow_id&.to_s
        @objective = objective.to_s
        @status = MissionStatus.coerce(status)
        @constraints = normalize_hash(constraints)
        @inputs = normalize_hash(inputs)
        @created_at = created_at || Time.now.utc
        @updated_at = updated_at || @created_at
        @step_runs = step_runs
      end

      def workflow_backed?
        !workflow_id.nil? && !workflow_id.empty?
      end

      def mark_running!
        @status = MissionStatus::RUNNING
        touch!
        self
      end

      def mark_completed!
        @status = MissionStatus::COMPLETED
        touch!
        self
      end

      def mark_failed!
        @status = MissionStatus::FAILED
        touch!
        self
      end

      def step_run(step_id)
        step_runs.find { |run| run.step_id == step_id.to_s }
      end

      def to_h
        {
          id: id.to_s,
          team_id: team_id,
          workflow_id: workflow_id,
          objective: objective,
          status: status.to_s,
          constraints: constraints,
          inputs: inputs,
          created_at: created_at.iso8601,
          updated_at: updated_at.iso8601,
          step_runs: step_runs.map(&:to_h)
        }
      end

      private

      def normalize_hash(value)
        case value
        when Hash
          value.transform_keys(&:to_s)
        when String
          JSON.parse(value)
        else
          {}
        end
      end

      def touch!
        @updated_at = Time.now.utc
      end
    end
  end
end
