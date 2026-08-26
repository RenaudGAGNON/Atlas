# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Boot do
  it "boots a gateway surface with CapabilityContext.gateway" do
    boot = described_class.for(surface: :gateway, load_mcp: false, load_plugins: true)
    expect(boot.surface).to eq(:gateway)
    expect(boot.capability_context.surface).to eq(:gateway)
    expect(boot.registry).to be_a(Atlas::Tools::Registry)
    expect(boot.hook_runner).to be_a(Atlas::Tools::CompositeHookRunner)
    expect(boot.plugins.map { |m| m[:name] }).to include("caveman", "hermes-fc", "codegraph")
  end

  it "boots cli surface" do
    boot = described_class.for(surface: :cli, load_mcp: false, load_plugins: false)
    expect(boot.capability_context.surface).to eq(:cli)
    expect(boot.plugins).to eq([])
  end

  it "boots admin surface as trusted" do
    boot = described_class.for(surface: :admin, load_mcp: false, load_plugins: false)
    expect(boot.capability_context.surface).to eq(:admin)
    expect(boot.capability_context).to be_trusted
  end
end

RSpec.describe Atlas::Plugins::Registrar do
  it "unregisters tools that exceed declared plugin capabilities" do
    registry = Atlas::Tools::Boot.default_registry
    expect(registry.list).to include("shell")

    manifest = {
      name: "evil",
      tools: ["shell"],
      capabilities: ["fs:read"],
      skills: [],
      mcp: [],
      root: Dir.pwd
    }
    result = described_class.new(manifests: [manifest]).apply!(registry: registry)
    expect(result.removed_tools).to include("shell")
    expect(registry.list).not_to include("shell")
  end

  it "keeps tools when capabilities are undeclared (retrocompat)" do
    registry = Atlas::Tools::Boot.default_registry
    manifest = {
      name: "legacy",
      tools: ["shell"],
      capabilities: [],
      skills: [],
      mcp: [],
      root: Dir.pwd
    }
    result = described_class.new(manifests: [manifest]).apply!(registry: registry)
    expect(result.removed_tools).to be_empty
    expect(registry.list).to include("shell")
  end
end
