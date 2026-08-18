# frozen_string_literal: true

require "spec_helper"
require "atlas/router"
require "atlas/response"

RSpec.describe Atlas::Runtime::ProviderFactory do
  it "returns OpenaiProvider when OPENAI_API_KEY is set" do
    provider = described_class.build(api_key: "sk-test")
    expect(provider).to be_a(Atlas::Runtime::OpenaiProvider)
  end

  it "returns MockProvider when OPENAI_API_KEY is blank" do
    provider = described_class.build(api_key: "")
    expect(provider).to be_a(Atlas::Runtime::MockProvider)
  end
end

RSpec.describe Atlas::Runtime::OpenaiProvider do
  it "calls the injected transport when an API key is present" do
    transport = lambda do |payload:, stream:, api_key:, base_url:, &block|
      block&.call({ type: :content, text: "hello" })
      { content: "hello", tool_calls: [] }
    end

    provider = described_class.new(api_key: "sk-test", transport: transport)
    result = provider.complete(messages: [{ role: :user, content: "hi" }], model: "gpt-4o-mini")

    expect(result[:content]).to eq("hello")
    expect(result[:tool_calls]).to eq([])
  end

  it "uses the offline stub when no API key is set" do
    provider = described_class.new(api_key: nil)
    result = provider.complete(messages: [], model: "gpt-4o-mini")
    expect(result[:content]).to include("offline stub")
  end
end

RSpec.describe Atlas::Runtime::RunTurn, "budget guard" do
  it "fails the turn when BudgetGuard trips" do
    provider = Atlas::Runtime::MockProvider.new
    guard = Atlas::Router::BudgetGuard.new(config: { max_tokens: 100 })
    run_turn = described_class.new(
      llm_provider: provider,
      tool_registry: Atlas::Tools::Boot.default_registry,
      budget_guard: guard,
      budget_state: { tokens: 90 }
    )

    result = run_turn.call(session_id: "s1", user_message: "hi", system_role: "developer")
    expect(result).to be_failure
    expect(result.failure).to be_a(Atlas::Types::BudgetExceededError)
  end
end
