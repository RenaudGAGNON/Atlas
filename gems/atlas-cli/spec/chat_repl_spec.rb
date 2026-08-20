# frozen_string_literal: true

require "spec_helper"
require "json"

RSpec.describe Atlas::CLI::ChatRepl do
  let(:tool_registry) do
    registry = Object.new
    def registry.with_context(_ctx)
      yield
    end

    def registry.llm_tools
      []
    end
    registry
  end

  it "reports when /stop has no active turn" do
    repl = described_class.new(run_turn: Object.new, tool_registry: tool_registry)
    expect { repl.handle_input("/stop") }.to output(/No active turn to interrupt/).to_stdout
  end

  it "compresses the last recorded budget plan on /compress" do
    counter = Atlas::Context::HeuristicTokenCounter.new
    tool = Atlas::Context::Slot.new(name: :tool_results, budget: 7_000, policy: :summarize)
    tool.pack!("tool output " * 2_000, counter: counter)
    plan = Atlas::Context::BudgetPlan.new(window: 32_000, slots: [tool], reserve_tokens: 4_800)
    Atlas::Context::BudgetSessionStore.record(plan)

    repl = described_class.new(run_turn: Object.new, tool_registry: tool_registry)
    expect { repl.handle_input("/compress") }.to output(/context_budget_plan/).to_stdout
    compressed = Atlas::Context::BudgetSessionStore.last
    expect(compressed.slots.first.budget).to eq(3_500)
  ensure
    Atlas::Context::BudgetSessionStore.clear!
  end

  it "passes an injected summarizer through /compress" do
    counter = Atlas::Context::HeuristicTokenCounter.new
    tool = Atlas::Context::Slot.new(name: :tool_results, budget: 7_000, policy: :summarize)
    tool.pack!("tool output " * 2_000, counter: counter)
    plan = Atlas::Context::BudgetPlan.new(window: 32_000, slots: [tool], reserve_tokens: 4_800)
    Atlas::Context::BudgetSessionStore.record(plan)
    summarizer = lambda { |_text, _budget, _counter| "llm compress" }

    repl = described_class.new(run_turn: Object.new, tool_registry: tool_registry, summarizer: summarizer)
    expect { repl.handle_input("/compress") }.to output(/context_budget_plan/).to_stdout
    expect(Atlas::Context::BudgetSessionStore.last.slots.first.content).to eq("llm compress")
  ensure
    Atlas::Context::BudgetSessionStore.clear!
  end
end
