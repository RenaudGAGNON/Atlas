# frozen_string_literal: true

module Atlas
  module Team
    class RoleYamlLoader
      include Atlas::Types::ResultMixin

      RoleSchema = Dry::Schema.Params do
        required(:role).filled(:string)
        optional(:toolset).array(:string)
        optional(:forbidden).array(:string)
        optional(:system_prompt_template).maybe(:string)
        optional(:orchestrator).maybe(:bool)
        optional(:delegates_to).array(:string)
        optional(:trust).maybe(:string)
        optional(:isolation).maybe(:string)
        optional(:permission_preset).maybe(:string)
        optional(:network_profile).maybe(:string)
        optional(:credential_scopes).array(:string)
      end

      def load_file(path)
        load_string(File.read(path))
      rescue Errno::ENOENT => e
        failure(e)
      end

      def load_string(yaml)
        raw = YAML.safe_load(yaml, permitted_classes: [Symbol], aliases: true)
        result = RoleSchema.call(raw)
        return failure(Atlas::Types::ValidationError.new(result.errors.to_h.to_json)) if result.failure?

        success(
          RoleProfile.new(
            role: result[:role],
            toolset: result[:toolset] || [],
            forbidden: result[:forbidden] || [],
            system_prompt_template: result[:system_prompt_template],
            orchestrator: result[:orchestrator] == true,
            delegates_to: result[:delegates_to] || [],
            trust: result[:trust],
            isolation: result[:isolation],
            permission_preset: result[:permission_preset],
            network_profile: result[:network_profile],
            credential_scopes: result[:credential_scopes] || []
          )
        )
      end
    end
  end
end
