# frozen_string_literal: true

require "psych"

module Atlas
  module Workflow
    class WorkflowYamlLoader
      include Atlas::Types::ResultMixin

      WORKFLOW_SCHEMA = Dry::Schema.Params do
        required(:workflow).hash do
          required(:id).filled(:string)
          required(:team).filled(:string)
          optional(:inputs).hash
          optional(:trigger).filled(:string)
          optional(:early_stop).hash do
            optional(:min_score)
          end
          required(:steps).array(:hash) do
            required(:id).filled(:string)
            required(:type).filled(:string)
            optional(:depends_on).array(:string)
            optional(:handler).filled(:string)
            optional(:role).filled(:string)
            optional(:inputs).array(:string)
            optional(:outputs).hash
            optional(:retry)
            optional(:timeout)
            optional(:on_failure).hash
            optional(:on_reject).hash do
              optional(:retry).filled(:string)
              optional(:max).filled(:integer)
            end
            optional(:when).filled(:string)
            optional(:always).filled(:bool)
            optional(:prompt).filled(:string)
            optional(:arms).array(:string)
            optional(:wait).filled(:string)
          end
        end
      end

      def load_file(path)
        data = Psych.safe_load_file(path, permitted_classes: [Date, Time], aliases: true)
        load_hash(data, source: path)
      end

      def load_string(yaml)
        data = Psych.safe_load(yaml, permitted_classes: [Date, Time], aliases: true)
        load_hash(data, source: "string")
      end

      def load_hash(data, source: "hash")
        result = WORKFLOW_SCHEMA.call(data)
        unless result.success?
          return failure(Atlas::Types::ValidationError.new(format_errors(result.errors.to_h, source)))
        end

        wf = result[:workflow]
        definition = WorkflowDefinition.new(
          id: wf[:id],
          team: wf[:team],
          inputs_schema: wf[:inputs] || {},
          steps: wf[:steps].map { |step| normalize_step(step) },
          early_stop_min_score: wf.dig(:early_stop, :min_score)
        )

        dag_result = DagValidator.validate!(definition.steps)
        return dag_result if dag_result.failure?

        success(definition)
      end

      private

      def normalize_step(step)
        {
          id: step[:id],
          type: step[:type],
          depends_on: step[:depends_on] || [],
          handler: step[:handler],
          role: step[:role],
          inputs: step[:inputs] || [],
          outputs: step[:outputs],
          retry_policy: step[:retry],
          timeout: step[:timeout],
          on_failure: step[:on_failure],
          on_reject: step[:on_reject],
          when: step[:when],
          always: step[:always] || false,
          prompt: step[:prompt],
          arms: step[:arms] || [],
          wait: step[:wait]
        }
      end

      def format_errors(errors, source)
        "Invalid workflow YAML (#{source}): #{errors}"
      end
    end
  end
end
