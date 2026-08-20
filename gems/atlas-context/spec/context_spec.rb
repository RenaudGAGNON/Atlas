# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Context::BuildContext do
  let(:counter) { Atlas::Context::HeuristicTokenCounter.new }

  it "packs 40k content under 85% of a 32k window" do
    huge = "x" * 40_000
    builder = described_class.new(
      token_counter: counter,
      recall_memory: ->(query:, limit:) { [{ content: huge }] },
      mission_summary: -> { "mission objective" }
    )

    result = builder.call(window: 32_000, system_role: "developer")
    expect(result).to be_success

    plan = result.value!
    max_alloc = (32_000 * Atlas::Context::BudgetPlan::MAX_ALLOC_RATIO).floor
    expect(plan.total_tokens).to be <= max_alloc
  end

  it "caches stable system prompt token counts" do
    builder = described_class.new(token_counter: counter, mission_summary: -> { "" })
    builder.call(window: 32_000, system_role: "developer")
    size_after_first = counter.cache_size
    builder.call(window: 32_000, system_role: "developer")
    expect(counter.cache_size).to eq(size_after_first)
  end
end

RSpec.describe Atlas::Context::BudgetPlan do
  it "rejects keep-policy overflow" do
    slot = Atlas::Context::Slot.new(name: :system, budget: 10, policy: :keep)
    expect do
      slot.pack!("#{"a" * 100}", counter: Atlas::Context::HeuristicTokenCounter.new)
    end.to raise_error(Atlas::Types::ValidationError)
  end
end

RSpec.describe Atlas::Context::BudgetSessionStore do
  it "records and returns the last plan" do
    slot = Atlas::Context::Slot.new(name: :system, budget: 100, policy: :keep)
    slot.pack!("hello", counter: Atlas::Context::HeuristicTokenCounter.new)
    plan = Atlas::Context::BudgetPlan.new(window: 1000, slots: [slot], reserve_tokens: 150)

    described_class.record(plan)
    expect(described_class.last).to eq(plan)
  end
end

RSpec.describe Atlas::Context::CompressPlan do
  it "repacks volatile slots under a tighter budget" do
    counter = Atlas::Context::HeuristicTokenCounter.new
    tool = Atlas::Context::Slot.new(name: :tool_results, budget: 7_000, policy: :summarize)
    tool.pack!("tool output " * 2_000, counter: counter)
    system = Atlas::Context::Slot.new(name: :system, budget: 4_000, policy: :keep)
    system.pack!("stable system", counter: counter)
    plan = Atlas::Context::BudgetPlan.new(window: 32_000, slots: [system, tool], reserve_tokens: 4_800)

    result = described_class.new(token_counter: counter).call(plan, ratio: 0.5)
    expect(result).to be_success
    compressed = result.value!
    tool_slot = compressed.slots.find { |slot| slot.name == :tool_results }
    expect(tool_slot.budget).to eq(3_500)
    expect(tool_slot.tokens_used).to be <= 3_500
    expect(compressed.slots.find { |slot| slot.name == :system }.content).to eq("stable system")
  end

  it "uses an injected summarizer when compressing" do
    counter = Atlas::Context::HeuristicTokenCounter.new
    tool = Atlas::Context::Slot.new(name: :tool_results, budget: 7_000, policy: :summarize)
    tool.pack!("tool output " * 2_000, counter: counter)
    plan = Atlas::Context::BudgetPlan.new(window: 32_000, slots: [tool], reserve_tokens: 4_800)
    summarizer = lambda { |_text, _budget, _counter| "LLM compressed" }

    result = described_class.new(token_counter: counter, summarizer: summarizer).call(plan, ratio: 0.5)
    expect(result.value!.slots.first.content).to eq("LLM compressed")
  end
end

RSpec.describe Atlas::Context::PackingPolicy do
  let(:counter) { Atlas::Context::HeuristicTokenCounter.new }

  it "keeps heuristic summarize as the default" do
    policy = described_class.new(:summarize)
    huge = "x" * 800
    result = policy.apply(huge, 20, counter: counter)
    expect(result[:action]).to eq(:summarize)
    expect(result[:content]).to include("[summarized]")
    expect(result[:tokens]).to be <= 20
  end

  it "uses an injected summarizer on overflow" do
    summarizer = lambda { |_text, _budget, _counter| "short llm summary" }
    policy = described_class.new(:summarize, summarizer: summarizer)
    result = policy.apply("x" * 800, 20, counter: counter)
    expect(result[:content]).to eq("short llm summary")
    expect(result[:tokens]).to be <= 20
  end

  it "falls back to heuristic when the summarizer times out" do
    summarizer = lambda { |_text, _budget, _counter| raise "slow" }
    policy = described_class.new(:summarize, summarizer: summarizer)
    result = policy.apply("x" * 800, 20, counter: counter)
    expect(result[:content]).to include("[summarized]")
    expect(result[:tokens]).to be <= 20
  end
end

RSpec.describe Atlas::Context::LlmSlotSummarizer do
  let(:counter) { Atlas::Context::HeuristicTokenCounter.new }

  it "returns LLM content and recrops to the slot budget" do
    complete = lambda { |messages:, model:|
      expect(model).to eq("local/qwen-7b")
      expect(messages.last[:content]).to include("alpha")
      { content: "tiny" }
    }
    summarizer = described_class.new(complete: complete, model: "local/qwen-7b")
    expect(summarizer.call("alpha " * 200, 10, counter)).to eq("tiny")
  end

  it "falls back to heuristic on timeout" do
    complete = lambda { |messages:, model:| raise Timeout::Error, "slow" }
    summarizer = described_class.new(complete: complete, model: "local/qwen-7b", timeout: 0.01)
    result = summarizer.call("x" * 800, 20, counter)
    expect(result).to include("[summarized]")
  end
end
