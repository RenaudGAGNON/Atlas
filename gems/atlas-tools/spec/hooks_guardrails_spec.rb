# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::DispatchPipeline do
  it "blocks shell via before_shell_execution hook" do
    deny = Class.new do
      include Atlas::Ports::HookRunner

      def emit(event:, payload: {})
        return Atlas::Tools::HookOutcome.deny("blocked") if event.to_s == "before_shell_execution"

        Atlas::Tools::HookOutcome.allow(params: payload[:params])
      end
    end.new

    registry = Atlas::Tools::Registry.new(
      granted_capabilities: Atlas::Tools::Capabilities::ALL,
      shell_approval: Atlas::Tools::ShellApproval::AutoApprove.new,
      hook_runner: deny,
      guardrails: Atlas::Tools::ParametricGuardrails.new
    )
    Atlas::Tools::Core.register_all(registry)

    registry.with_context(Atlas::Tools::ExecutionContext.new) do
      response = registry.dispatch("shell", arguments: { command: "echo hi" })
      expect(response.code).to eq(:TOOL_DENIED)
      expect(response.text_content).to include("blocked")
    end
  end
end

RSpec.describe Atlas::Tools::ParametricGuardrails do
  it "denies configured shell patterns" do
    guardrails = described_class.new(
      config: { "guardrails" => { "shell" => { "deny_patterns" => ["git push"] } } }
    )
    check = guardrails.check_input(
      tool: "shell",
      params: { command: "git push origin main" },
      context: Atlas::Tools::ExecutionContext.new
    )
    expect(check.ok).to be(false)
  end

  it "denies when subagent depth exceeds max" do
    guardrails = described_class.new(
      config: { "guardrails" => { "subagent" => { "max_depth" => 1 } } }
    )
    ctx = Atlas::Tools::ExecutionContext.new(subagent_depth: 2)
    check = guardrails.check_input(tool: "echo", params: { message: "x" }, context: ctx)
    expect(check.ok).to be(false)
  end
end
