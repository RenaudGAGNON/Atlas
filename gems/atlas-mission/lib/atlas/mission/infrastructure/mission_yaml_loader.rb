# frozen_string_literal: true

module Atlas
  module Mission
    class MissionYamlLoader
      include Atlas::Types::ResultMixin

      MissionSchema = Dry::Schema.Params do
        required(:mission).hash do
          required(:id).filled(:string)
          required(:objective).filled(:string)
          optional(:project).maybe(:string)
          optional(:team).maybe(:string)
          optional(:constraints).hash
          optional(:success_criteria).array(:string)
          optional(:roles).array(:string)
        end
      end

      def load_file(path)
        load_string(File.read(path))
      rescue Errno::ENOENT => e
        failure(e)
      end

      def load_string(yaml)
        raw = YAML.safe_load(yaml, permitted_classes: [Symbol], aliases: true)
        result = MissionSchema.call(raw)
        return failure(Atlas::Types::ValidationError.new(result.errors.to_h.to_json)) if result.failure?

        attrs = result[:mission]
        team_id = attrs[:team] || attrs[:project] || "default"
        success(
          {
            id: attrs[:id],
            team_id: team_id,
            objective: attrs[:objective],
            constraints: attrs[:constraints] || {},
            success_criteria: attrs[:success_criteria] || [],
            roles: attrs[:roles] || []
          }
        )
      end
    end
  end
end
