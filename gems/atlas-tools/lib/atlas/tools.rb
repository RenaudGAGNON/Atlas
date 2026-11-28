# frozen_string_literal: true

require "dry/schema"

require "atlas/types"
require "atlas/ports"
require "atlas/response"

require_relative "tools/version"
require_relative "tools/capabilities"
require_relative "tools/execution_context"
require_relative "tools/security_profile"
require_relative "tools/capability_context"
require_relative "tools/shell_filter"
require_relative "tools/path_policy"
require_relative "tools/atlas_protection"
require_relative "tools/policy_gate"
require_relative "tools/hook_outcome"
require_relative "tools/noop_hook_runner"
require_relative "tools/script_hook_runner"
require_relative "tools/composite_hook_runner"
require_relative "tools/parametric_guardrails"
require_relative "tools/shell_approval"
require_relative "tools/schema_converter"
require_relative "tools/param_aliases"
require_relative "tools/definition"
require_relative "tools/dsl"
require_relative "tools/dispatch_pipeline"
require_relative "tools/registry"
require_relative "tools/sandbox"
require_relative "tools/network_profile"
require_relative "tools/egress_proxy"
require_relative "tools/egress/http_proxy"
require_relative "tools/credential_broker"
require_relative "tools/secret_ref_resolver"
require_relative "tools/desktop"
require_relative "tools/taint_tracker"
require_relative "tools/session_security"
require_relative "tools/core"
require_relative "tools/tool_pack_loader"
require_relative "tools/workflow_handlers"

module Atlas
  module Tools
    class Error < Atlas::Error; end

    module Boot
      module_function

      def default_registry(
        granted_capabilities: Capabilities::ALL,
        shell_approval: ShellApproval::AutoApprove.new,
        capability_context: nil,
        hook_runner: nil,
        guardrails: nil,
        load_tool_packs: true
      )
        Registry.new(
          granted_capabilities: granted_capabilities,
          shell_approval: shell_approval,
          capability_context: capability_context,
          hook_runner: hook_runner || default_hook_runner,
          guardrails: guardrails || ParametricGuardrails.load_default
        ).tap do |registry|
          Core.register_all(registry)
          ToolPackLoader.new.register_all!(registry) if load_tool_packs
        end
      end

      def default_hook_runner
        script = ScriptHookRunner.load_default
        plugin_hooks = lambda do |event, payload|
          next payload unless defined?(Atlas::Plugin)

          Atlas::Plugin.registry.run_hook(event, payload)
        end
        CompositeHookRunner.new(script_runner: script, plugin_hooks: plugin_hooks)
      end
    end
  end
end
