# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Supervisor::MemoryContextWiring do
  it "resolves the summarize router rule" do
    expect(described_class.summarize_model).to eq("openai/gpt-4o-mini")
  end

  it "does not wire an LLM summarizer without a key" do
    provider = Object.new
    expect(described_class.slot_summarizer(llm_provider: provider)).to be_nil
  end

  it "wires LlmSlotSummarizer when ATLAS_LLM_SUMMARIZE=1" do
    previous = ENV["ATLAS_LLM_SUMMARIZE"]
    ENV["ATLAS_LLM_SUMMARIZE"] = "1"
    provider = Object.new
    def provider.complete(messages:, model:)
      { content: "ok" }
    end

    summarizer = described_class.slot_summarizer(llm_provider: provider)
    expect(summarizer).to be_a(Atlas::Context::LlmSlotSummarizer)
  ensure
    if previous
      ENV["ATLAS_LLM_SUMMARIZE"] = previous
    else
      ENV.delete("ATLAS_LLM_SUMMARIZE")
    end
  end
end
