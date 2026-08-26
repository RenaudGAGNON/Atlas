# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Team::OrgRegistry do
  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:registry) { described_class.new(config_root: config_root) }

  it "loads the dev service as default orchestrator architect" do
    service = registry.default_service
    expect(service.id).to eq("dev")
    expect(service.orchestrator_role).to eq("architect")
    expect(service.escalation_order).to include("improvement")
  end

  it "finds services by team" do
    expect(registry.for_team("marketing").orchestrator_role).to eq("lead")
  end
end

RSpec.describe Atlas::Team::SoulLoader do
  let(:config_root) { File.expand_path("../../../..", __dir__) }

  it "loads architect soul markdown" do
    profile = Atlas::Team::TeamRegistry.new(config_root: config_root).role_profile("architect").value!
    body = described_class.new(config_root: config_root).load(profile)
    expect(body).to include("orchestrator")
  end
end
