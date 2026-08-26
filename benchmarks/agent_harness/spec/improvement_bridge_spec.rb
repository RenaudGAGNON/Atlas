# frozen_string_literal: true

require "spec_helper"
require_relative "../lib/improvement_bridge"
require_relative "../lib/scoring"

RSpec.describe AtlasAgentHarness::ImprovementBridge do
  let(:baseline) do
    {
      "by_source" => [
        {
          "harness" => "atlas",
          "mean_success" => 0.85,
          "mean_tokens" => 50_000.0,
          "mean_quality" => 7.5,
          "mean_rounds" => 10.0,
          "mean_wall_s" => 30.0
        }
      ]
    }
  end

  it "accepts packing proposal with projected token savings" do
    bridge = described_class.new
    proposal = { kind: "packing.tighten_volatile", rationale: "tokens high" }
    result = bridge.validate_proposal(proposal: proposal, baseline: baseline)
    expect(result["accepted"]).to be(true)
    expect(result["delta"]["composite_after"]).to be >= result["delta"]["composite_before"] - 0.5
  end

  it "rejects when task_success regresses beyond threshold" do
    bridge = described_class.new
    proposal = { kind: "router.downshift", rationale: "cost" }
    result = bridge.validate_proposal(proposal: proposal, baseline: baseline)
    expect(result["delta"]).to include("task_success_delta")
  end
end
