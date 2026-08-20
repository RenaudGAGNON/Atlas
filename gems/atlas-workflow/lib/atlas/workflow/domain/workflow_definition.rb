# frozen_string_literal: true

module Atlas
  module Workflow
    class WorkflowDefinition
      attr_reader :id, :team, :inputs_schema, :steps, :early_stop_min_score

      def initialize(id:, team:, inputs_schema: {}, steps: [], early_stop_min_score: nil)
        @id = WorkflowId.new(id)
        @team = team.to_s
        @inputs_schema = normalize_inputs_schema(inputs_schema)
        @steps = build_steps(steps)
        @early_stop_min_score = coerce_score(early_stop_min_score)

        validate!
        @steps_by_id = @steps.to_h { |step| [step.id, step] }
        freeze
      end

      def step(id)
        steps_by_id[id.to_s]
      end

      def step_ids
        steps.map(&:id)
      end

      private

      attr_reader :steps_by_id

      def build_steps(raw_steps)
        Array(raw_steps).map do |attrs|
          next attrs if attrs.is_a?(StepDefinition)

          StepDefinition.new(**attrs.transform_keys(&:to_sym))
        end
      end

      def normalize_inputs_schema(schema)
        return {} if schema.nil?

        schema.transform_keys(&:to_s)
      end

      def coerce_score(value)
        return nil if value.nil? || value.to_s.strip.empty?

        Float(value)
      rescue ArgumentError, TypeError
        raise Atlas::Types::ValidationError, "early_stop.min_score must be a number"
      end

      def validate!
        raise Atlas::Types::ValidationError, "team cannot be blank" if team.empty?

        ids = steps.map(&:id)
        duplicates = ids.group_by(&:itself).select { |_, group| group.size > 1 }.keys
        raise Atlas::Types::ValidationError, "duplicate step ids: #{duplicates.join(', ')}" if duplicates.any?

        unknown_deps = steps.flat_map do |step|
          step.depends_on.reject { |dep| ids.include?(dep) }
        end.uniq
        return if unknown_deps.empty?

        raise Atlas::Types::ValidationError, "unknown depends_on: #{unknown_deps.join(', ')}"
      end
    end
  end
end
