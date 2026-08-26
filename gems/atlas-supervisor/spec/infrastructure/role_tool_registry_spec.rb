# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Supervisor::RoleToolRegistry do
  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:team_registry) { Atlas::Team::TeamRegistry.new(config_root: config_root) }
  let(:base_registry) { Atlas::Tools::Boot.default_registry }
  let(:role_registry) { described_class.new(base_registry: base_registry, team_registry: team_registry) }

  describe "#for_role" do
    it "denies write_file for reviewer" do
      registry = role_registry.for_role("reviewer")
      expect(registry.list).not_to include("write_file")
      expect(registry.list).to include("read_file")
    end

    it "allows write_file for developer" do
      registry = role_registry.for_role("developer")
      expect(registry.list).to include("write_file", "shell")
    end

    it "inherits guardrails from the base registry" do
      expect(role_registry.for_role("developer").guardrails).to equal(base_registry.guardrails)
      expect(role_registry.for_role("reviewer").hook_runner).to equal(base_registry.hook_runner)
    end
  end

  describe "#tool_allowed?" do
    it "returns false when reviewer attempts write_file" do
      expect(role_registry.tool_allowed?("reviewer", "write_file")).to be(false)
    end
  end
end
