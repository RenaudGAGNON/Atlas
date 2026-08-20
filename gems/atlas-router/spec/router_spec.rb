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

  it "does not invoke a classifier when YAML already matches" do
    called = false
    classifier = lambda { |task:, labels:|
      called = true
      { task_role: "architect" }
    }
    resolver = described_class.new(
      config: { "router" => { "default_model" => "local/test", "rules" => [
        { "match" => { "task_role" => "developer" }, "model" => "openai/gpt-4o" }
      ] } },
      classifier: classifier
    )
    spec = resolver.call(task: { task_role: "developer" }).value!
    expect(spec.model).to eq("openai/gpt-4o")
    expect(called).to be(false)
  end

  it "uses an injected classifier when role and type are missing" do
    classifier = lambda { |task:, labels:|
      expect(labels[:task_roles]).to include("architect")
      { task_role: "architect" }
    }
    resolver = described_class.new(
      config: {
        "router" => {
          "default_model" => "local/test",
          "rules" => [{ "match" => { "task_role" => "architect" }, "model" => "anthropic/claude-sonnet-4" }]
        }
      },
      classifier: classifier
    )
    spec = resolver.call(task: { objective: "design the API" }).value!
    expect(spec.model).to eq("anthropic/claude-sonnet-4")
    expect(spec.rule_matched).to eq("architect")
  end

  it "falls back to the default model when the classifier fails" do
    classifier = lambda { |task:, labels:| raise "llm down" }
    resolver = described_class.new(
      config: { "router" => { "default_model" => "local/test" } },
      classifier: classifier
    )
    spec = resolver.call(task: { objective: "unclear" }).value!
    expect(spec.model).to eq("local/test")
  end

  it "keeps the classifier off by default" do
    expect(described_class.new.classifier_enabled?).to be(false)
  end
end

RSpec.describe Atlas::Router::LlmTaskClassifier do
  it "parses a JSON role from the LLM" do
    complete = lambda { |messages:, model:|
      expect(model).to eq("openai/gpt-4o-mini")
      { content: '{"task_role":"developer"}' }
    }
    classifier = described_class.new(complete: complete, model: "openai/gpt-4o-mini")
    result = classifier.call(task: { objective: "write code" }, labels: { task_roles: %w[developer reviewer] })
    expect(result[:task_role]).to eq("developer")
  end

  it "returns nil when the LLM payload is invalid" do
    complete = lambda { |messages:, model:| { content: "not json" } }
    classifier = described_class.new(complete: complete, model: "openai/gpt-4o-mini")
    expect(classifier.call(task: {}, labels: { task_roles: ["developer"] })).to be_nil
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
