# frozen_string_literal: true

module Atlas
  module Team
    class RoleProfile
      TOOL_CAPABILITIES = {
        "read_file" => %w[fs:read],
        "write_file" => %w[fs:write],
        "patch_file" => %w[fs:read fs:write],
        "grep" => %w[fs:read shell:cwd],
        "shell" => %w[shell:exec],
        "memory" => %w[memory:read memory:write],
        "echo" => [],
        "todo" => []
      }.freeze

      attr_reader :role, :toolset, :forbidden, :system_prompt_template

      def initialize(role:, toolset: [], forbidden: [], system_prompt_template: nil)
        @role = role.to_s
        @toolset = Array(toolset).map(&:to_s)
        @forbidden = Array(forbidden).map(&:to_s)
        @system_prompt_template = system_prompt_template
      end

      def allowed_tools
        toolset - forbidden
      end

      def granted_capabilities
        caps = allowed_tools.flat_map { |tool| TOOL_CAPABILITIES.fetch(tool, []) }
        forbidden.flat_map { |tool| TOOL_CAPABILITIES.fetch(tool, []) }.each do |cap|
          caps.delete(cap)
        end
        caps.uniq
      end

      def tool_allowed?(tool_name)
        name = tool_name.to_s
        return false if forbidden.include?(name)

        allowed_tools.include?(name)
      end
    end
  end
end
