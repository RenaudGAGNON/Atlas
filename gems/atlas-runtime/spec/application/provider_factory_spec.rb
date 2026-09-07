# frozen_string_literal: true

require "spec_helper"
require "atlas/router"
require "atlas/response"

RSpec.describe Atlas::Runtime::ProviderFactory do
  it "returns OpenaiProvider when OPENAI_API_KEY is set" do
    original_or = ENV["OPENROUTER_API_KEY"]
    original_openai = ENV["OPENAI_API_KEY"]
    ENV.delete("OPENROUTER_API_KEY")
    ENV["OPENAI_API_KEY"] = "sk-test"
    provider = described_class.build
    expect(provider).to be_a(Atlas::Runtime::OpenaiProvider)
  ensure
    ENV["OPENROUTER_API_KEY"] = original_or
    ENV["OPENAI_API_KEY"] = original_openai
  end

  it "returns OpenaiProvider when OPENROUTER_API_KEY is set" do
    original = ENV["OPENROUTER_API_KEY"]
    ENV["OPENROUTER_API_KEY"] = "or-test"
    ENV.delete("OPENAI_API_KEY")
    provider = described_class.build
    expect(provider).to be_a(Atlas::Runtime::OpenaiProvider)
  ensure
    ENV["OPENROUTER_API_KEY"] = original
  end

  it "returns MockProvider when no keys and dev mock" do
    original_or = ENV["OPENROUTER_API_KEY"]
    original_dev = ENV["ATLAS_DEV_MOCK"]
    ENV.delete("OPENROUTER_API_KEY")
    ENV["ATLAS_DEV_MOCK"] = "1"
    provider = described_class.build(api_key: "")
    expect(provider).to be_a(Atlas::Runtime::MockProvider)
  ensure
    ENV["OPENROUTER_API_KEY"] = original_or
    ENV["ATLAS_DEV_MOCK"] = original_dev
  end
end

RSpec.describe Atlas::Runtime::OpenaiProvider do
  it "calls the injected transport when an API key is present" do
    transport = lambda do |payload:, stream:, api_key:, base_url:, request_id: nil, extra_headers: {}, &block|
      block&.call({ type: :content, text: "hello" })
      { content: "hello", tool_calls: [] }
    end

    provider = described_class.new(api_key: "sk-test", transport: transport)
    result = provider.complete(messages: [{ role: :user, content: "hi" }], model: "gpt-4o-mini")

    expect(result[:content]).to eq("hello")
    expect(result[:tool_calls]).to eq([])
  end

  it "raises when no API key and dev mock disabled" do
    provider = described_class.new(api_key: nil)
    expect do
      provider.complete(messages: [], model: "gpt-4o-mini")
    end.to raise_error(Atlas::Runtime::Error, /API key missing/)
  end

  it "uses the offline stub when dev mock enabled" do
    original = ENV["ATLAS_DEV_MOCK"]
    ENV["ATLAS_DEV_MOCK"] = "1"
    provider = described_class.new(api_key: nil)
    result = provider.complete(messages: [], model: "gpt-4o-mini")
    expect(result[:content]).to include("offline stub")
  ensure
    ENV["ATLAS_DEV_MOCK"] = original
  end

  it "preserves nested function.parameters from llm_definition shape" do
    captured = nil
    transport = lambda do |payload:, stream:, api_key:, base_url:, request_id: nil, extra_headers: {}, &block|
      captured = payload
      { content: "ok", tool_calls: [] }
    end

    tools = [
      {
        type: "function",
        function: {
          name: "shell",
          description: "Execute a shell command",
          parameters: {
            type: "object",
            properties: { "command" => { type: "string" } },
            required: ["command"]
          }
        }
      }
    ]

    provider = described_class.new(api_key: "sk-test", transport: transport)
    provider.complete(messages: [{ role: :user, content: "hi" }], model: "gpt-4o-mini", tools: tools)

    fn = captured.dig(:tools, 0, :function)
    params = fn[:parameters]
    expect(params[:properties] || params["properties"]).to include("command" => hash_including(type: "string"))
    expect(params[:required] || params["required"]).to eq(["command"])
    expect(fn[:description]).to eq("Execute a shell command")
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
