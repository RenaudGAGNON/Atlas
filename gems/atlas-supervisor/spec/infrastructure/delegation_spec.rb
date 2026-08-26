# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Supervisor::SubagentRunner do
  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:team_registry) { Atlas::Team::TeamRegistry.new(config_root: config_root) }
  let(:provider) { Atlas::Runtime::MockProvider.new }

  before do
    provider.register("reviewer") { { content: "APPROVE: looks good", tool_calls: [] } }
  end

  it "runs a sibling reviewer with isolated context" do
    runner = described_class.new(llm_provider: provider, team_registry: team_registry)
    parent = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd, team_id: "dev", role: "developer")
    result = runner.call(parent_ctx: parent, role: "reviewer", task: "Review the diff")

    expect(result).to be_success
    expect(result.value![:status]).to eq("ok")
    expect(result.value![:summary]).to include("APPROVE")
  end

  it "rejects depth beyond max" do
    runner = described_class.new(llm_provider: provider, team_registry: team_registry, max_depth: 1)
    parent = Atlas::Tools::ExecutionContext.new(subagent_depth: 1, role: "developer")
    result = runner.call(parent_ctx: parent, role: "reviewer", task: "x")
    expect(result).to be_failure
  end
end

RSpec.describe Atlas::Supervisor::DelegationBus do
  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:team_registry) { Atlas::Team::TeamRegistry.new(config_root: config_root) }
  let(:org_registry) { Atlas::Team::OrgRegistry.new(config_root: config_root) }
  let(:provider) { Atlas::Runtime::MockProvider.new }
  let(:bus) do
    described_class.new(
      llm_provider: provider,
      team_registry: team_registry,
      org_registry: org_registry
    )
  end

  it "escalates from dev to improvement" do
    ctx = Atlas::Tools::ExecutionContext.new(team_id: "dev", role: "architect", escalate_count: 0)
    result = bus.escalate_to_service(ctx, service: "improvement", task: "tune prompts")
    expect(result).to be_success
    expect(result.value![:team]).to eq("improvement")
    expect(result.value![:role]).to eq("lead")
    expect(bus.take_owner![:escalate_count]).to eq(1)
  end

  it "refuses escalate loops beyond max" do
    ctx = Atlas::Tools::ExecutionContext.new(team_id: "dev", role: "architect", escalate_count: 1)
    result = bus.escalate_to_service(ctx, service: "improvement", task: "again")
    expect(result).to be_failure
  end

  it "routes to a sibling role" do
    ctx = Atlas::Tools::ExecutionContext.new(team_id: "dev", role: "architect")
    result = bus.route_to_role(ctx, role: "developer", task: "implement oauth")
    expect(result).to be_success
    expect(result.value![:role]).to eq("developer")
  end
end
