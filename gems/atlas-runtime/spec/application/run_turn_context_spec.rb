# frozen_string_literal: true

require "spec_helper"
require "atlas/context"

RSpec.describe Atlas::Runtime::RunTurn, "context builder integration" do
  let(:session_id) { SecureRandom.uuid }
  let(:tool_registry) { Atlas::Tools::Boot.default_registry }
  let(:provider) { Atlas::Runtime::MockProvider.new }
  let(:context_builder) do
    Atlas::Context::BuildContext.new(
      mission_summary: -> { "test mission" }
    )
  end
  let(:run_turn) do
    described_class.new(
      llm_provider: provider,
      tool_registry: tool_registry,
      context_builder: context_builder
    )
  end

  before do
    provider.register("developer") do |_messages|
      { content: "done", tool_calls: [] }
    end
  end

  it "uses BuildContext and records budget plan" do
    tool_registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = run_turn.call(
        session_id: session_id,
        user_message: "hello",
        system_role: "developer"
      )
      expect(result).to be_success
    end

    plan = Atlas::Context::BudgetSessionStore.last
    expect(plan).not_to be_nil
    expect(plan.to_h[:event]).to eq("context_budget_plan")
  end

  it "does not end the post-tool LLM request on an assistant turn" do
    captured = []
    provider.register("developer") do |messages|
      captured << messages
      if captured.length == 1
        {
          content: "Looking that up…",
          tool_calls: [
            { id: "call_echo", name: "echo", arguments: '{"message":"hi"}' }
          ]
        }
      else
        { content: "Echo received.", tool_calls: [] }
      end
    end

    tool_registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = run_turn.call(
        session_id: session_id,
        user_message: "say hi",
        system_role: "developer"
      )
      expect(result).to be_success
      expect(result.value![:assistant_message]).to eq("Echo received.")
    end

    expect(captured.length).to eq(2)
    last_dialog = captured[1].reverse.find do |message|
      %w[user assistant].include?((message[:role] || message["role"]).to_s)
    end
    expect(last_dialog[:role].to_s).to eq("user")
  end
end

require "securerandom"
