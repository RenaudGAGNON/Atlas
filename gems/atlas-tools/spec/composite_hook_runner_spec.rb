# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::CompositeHookRunner do
  it "runs script then plugin hooks in order" do
    script = Class.new do
      def emit(event:, payload: {})
        Atlas::Tools::HookOutcome.allow(params: payload.merge(script: true))
      end
    end.new
    plugins = ->(_event, payload) { payload.merge(plugin: true) }
    runner = described_class.new(script_runner: script, plugin_hooks: plugins)
    outcome = runner.emit(event: "pre_tool_use", payload: { tool: "echo" })
    expect(outcome.params[:script]).to be(true)
    expect(outcome.params[:plugin]).to be(true)
  end

  it "short-circuits on script deny" do
    script = Class.new do
      def emit(event:, payload: {})
        Atlas::Tools::HookOutcome.deny("nope")
      end
    end.new
    called = false
    plugins = lambda { |*|
      called = true
      {}
    }
    runner = described_class.new(script_runner: script, plugin_hooks: plugins)
    outcome = runner.emit(event: "pre_tool_use", payload: {})
    expect(outcome).to be_deny
    expect(called).to be(false)
  end
end
