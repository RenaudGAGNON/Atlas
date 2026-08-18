# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Router::ResolveModel do
  let(:config_path) { File.expand_path("../../../config/router.yml", __dir__) }

  it "maps task_role to model from YAML rules" do
    resolver = described_class.new(config_path: config_path)
    spec = resolver.call(task: { task_role: "architect" }).value!
    expect(spec.model).to eq("anthropic/claude-sonnet-4")
  end

  it "falls back to global default" do
    resolver = described_class.new(config: { "router" => { "default_model" => "local/test" } })
    spec = resolver.call(task: { task_role: "unknown" }).value!
    expect(spec.model).to eq("local/test")
  end

  it "finds repo config/router.yml by default" do
    resolver = described_class.new
    spec = resolver.call(task: { task_role: "architect" }).value!
    expect(spec.model).to eq("anthropic/claude-sonnet-4")
  end
end

RSpec.describe Atlas::Router::BudgetGuard do
  it "returns BUDGET_EXCEEDED when tokens over limit" do
    guard = described_class.new(config: { max_tokens: 100 })
    result = guard.call(budget_state: { tokens: 90 }, estimate: 20)
    expect(result).to be_failure
    expect(result.failure.code).to eq(Atlas::Response::Codes::BUDGET_EXCEEDED)
  end
end

RSpec.describe Atlas::Router::FallbackChain do
  it "tries next provider on 429" do
    primary = Class.new do
      def complete(**)
        raise Atlas::Router::FallbackChain::ProviderError.new("rate limited", status: 429)
      end
    end.new

    fallback = Class.new do
      def complete(**)
        { content: "fallback ok", tool_calls: [] }
      end
    end.new

    chain = described_class.new(primary: primary, fallbacks: [fallback])
    response = chain.complete(messages: [], model: "test")
    expect(response[:content]).to eq("fallback ok")
  end
end
