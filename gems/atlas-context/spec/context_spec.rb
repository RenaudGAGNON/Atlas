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
