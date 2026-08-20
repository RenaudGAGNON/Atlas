# frozen_string_literal: true

module Atlas
  module Team
    class TeamYamlLoader
      include Atlas::Types::ResultMixin

      TeamSchema = Dry::Schema.Params do
        required(:team).hash do
          required(:id).filled(:string)
          optional(:description).maybe(:string)
          optional(:default_workflow).maybe(:string)
          optional(:roles).array(:string)
          optional(:workflows).array(:string)
          optional(:success_metrics).array(:string)
          optional(:role_profiles).maybe(:string)
          optional(:early_stop).hash do
            optional(:min_score)
          end
        end
      end

      def load_file(path)
        load_string(File.read(path))
      rescue Errno::ENOENT => e
        failure(e)
      end

      def load_string(yaml)
        raw = YAML.safe_load(yaml, permitted_classes: [Symbol], aliases: true)
        result = TeamSchema.call(raw)
        return failure(Atlas::Types::ValidationError.new(result.errors.to_h.to_json)) if result.failure?

        attrs = result[:team]
        success(
          TeamDefinition.new(
            id: attrs[:id],
            description: attrs[:description],
            default_workflow: attrs[:default_workflow],
            roles: attrs[:roles] || [],
            workflows: attrs[:workflows] || [],
            success_metrics: attrs[:success_metrics] || [],
            role_profiles_dir: attrs[:role_profiles],
            early_stop_min_score: attrs.dig(:early_stop, :min_score)
          )
        )
      end
    end
  end
end
