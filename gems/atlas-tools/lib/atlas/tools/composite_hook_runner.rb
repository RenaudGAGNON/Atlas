# frozen_string_literal: true

module Atlas
  module Tools
    # Dispatches script hooks (YAML) and optional in-process plugin hooks behind Ports::HookRunner.
    class CompositeHookRunner
      include Atlas::Ports::HookRunner

      PLUGIN_EVENTS = %i[
        pre_llm_call post_tool_call format_tools_for_prompt
        parse_tool_calls format_tool_result_for_context
        pre_tool_use post_tool_use post_tool_use_failure
        before_shell_execution after_shell_execution
        session_start session_end
      ].freeze

      def initialize(script_runner: nil, plugin_hooks: nil)
        @script_runner = script_runner || NoopHookRunner.new
        @plugin_hooks = plugin_hooks
      end

      def emit(event:, payload: {})
        outcome = @script_runner.emit(event: event, payload: payload)
        return outcome if outcome.respond_to?(:deny?) && outcome.deny?

        params = if outcome.respond_to?(:params) && outcome.params
                   outcome.params
                 else
                   payload
                 end

        params = run_plugin_hook(event, params)
        return HookOutcome.deny("plugin denied") if params == :deny

        if outcome.respond_to?(:modify?) && outcome.modify?
          HookOutcome.modify(params, reason: outcome.reason)
        else
          HookOutcome.allow(params: params)
        end
      end

      def run_plugin_hook(event, payload)
        return payload unless @plugin_hooks
        return payload unless PLUGIN_EVENTS.include?(event.to_sym)

        @plugin_hooks.call(event.to_sym, payload)
      rescue StandardError
        payload
      end
    end
  end
end
