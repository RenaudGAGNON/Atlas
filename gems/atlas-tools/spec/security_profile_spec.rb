# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::SecurityProfile do
  it "bumps untrusted process to microvm" do
    profile = described_class.new(trust: "untrusted", isolation: "process")
    expect(profile.isolation).to eq("microvm")
  end

  it "merges more restrictive with subagent floor" do
    parent = described_class.new(trust: "trusted", isolation: "process")
    child = parent.merge_more_restrictive(described_class.for_subagent_floor)
    expect(child.trust).to eq("untrusted")
    expect(child.isolation).to eq("container")
  end

  it "resolves surface defaults for gateway" do
    profile = described_class.from_agent({}, surface: :gateway)
    expect(profile.trust).to eq("normal")
    expect(profile.isolation).to eq("container")
  end
end

RSpec.describe Atlas::Tools::CapabilityContext do
  it "exposes trust_level continuum" do
    ctx = described_class.cli
    expect(ctx.trusted?).to be(true)
    expect(ctx.trust_level).to eq("trusted")

    gw = described_class.gateway
    expect(gw.trust_level).to eq("normal")
    expect(gw.trusted?).to be(false)
  end
end
