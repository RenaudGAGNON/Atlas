# frozen_string_literal: true

require "dry/schema"

require "atlas/types"
require "atlas/ports"
require "atlas/response"

require_relative "tools/version"
require_relative "tools/capabilities"
require_relative "tools/execution_context"
require_relative "tools/shell_approval"
require_relative "tools/schema_converter"
require_relative "tools/definition"
require_relative "tools/dsl"
require_relative "tools/registry"
require_relative "tools/core"
require_relative "tools/workflow_handlers"

module Atlas
  module Tools
    class Error < Atlas::Error; end

    module Boot
      module_function

      def default_registry(
        granted_capabilities: Capabilities::ALL,
        shell_approval: ShellApproval::AutoApprove.new
      )
        Registry.new(
          granted_capabilities: granted_capabilities,
          shell_approval: shell_approval
        ).tap { |registry| Core.register_all(registry) }
      end
    end
  end
end
